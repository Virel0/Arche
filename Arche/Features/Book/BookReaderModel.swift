import SwiftUI
import Observation

/// A place in a book. `page == -1` is the chapter's opener; `chapter == count` is the end page.
struct BookPosition: Hashable, Comparable {
    var chapter: Int
    var page: Int
    static let opener = -1

    static func < (a: BookPosition, b: BookPosition) -> Bool {
        (a.chapter, a.page) < (b.chapter, b.page)
    }
}

@Observable
final class BookReaderModel {
    enum State: Equatable { case loading, ready, failed(String) }

    struct ResumeNote: Equatable {
        let chapter: String
        let snippet: String
        let when: Date
    }

    let entry: LibraryEntry
    let client: MeleteClient
    private let settings: ReaderSettings
    private let progress: ProgressStore

    private(set) var manifest: BookManifest?
    private(set) var state: State = .loading
    private(set) var position = BookPosition(chapter: 0, page: 0)
    /// Increases whenever pages are re-laid out, so the pager reloads what it shows.
    private(set) var layoutVersion = 0
    /// Increases when the reader jumps (contents, scrubber), so the pager moves without animation.
    private(set) var jumpVersion = 0
    var resumeNote: ResumeNote?
    /// Where the reader was before a jump, so they can go back (Kindle's Page Flip idea).
    private(set) var returnPoint: BookPosition?
    /// Set by the reader screen: open another publication, or close this one.
    @ObservationIgnored var openNext: (LibraryEntry) -> Void = { _ in }
    @ObservationIgnored var close: () -> Void = {}

    /// The next book in the same series, if the library has it.
    var nextInSeries: LibraryEntry? {
        client.library.filter { $0.series == entry.series && $0.kind == .book && $0.order > entry.order }
            .min { $0.order < $1.order }
    }

    @ObservationIgnored private var chapters: [Int: BookChapter] = [:]
    @ObservationIgnored private var layouts: [Int: ChapterLayout] = [:]
    @ObservationIgnored private var images: [String: UIImage] = [:]
    @ObservationIgnored private var inFlight: [Int: Task<BookChapter, Error>] = [:]
    @ObservationIgnored private var shownAt = Date.now
    @ObservationIgnored private var styleKey = ""
    /// The size of one page: the whole screen, or half of it when two pages sit side by side.
    private(set) var pageSize: CGSize = .zero
    private(set) var screenSize: CGSize = .zero
    private(set) var insets = UIEdgeInsets.zero
    /// Two pages side by side, like an open book: landscape iPad, paged reading, and the
    /// reader has "Two pages in landscape" on.
    private(set) var twoUp = false

    init(entry: LibraryEntry, client: MeleteClient, settings: ReaderSettings, progress: ProgressStore) {
        self.entry = entry
        self.client = client
        self.settings = settings
        self.progress = progress
    }

    var chapterCount: Int { manifest?.toc.count ?? 0 }
    var totalWords: Int { manifest?.metadata.words ?? entry.words ?? 1 }
    func chapter(_ index: Int) -> BookChapter? { chapters[index] }
    func layout(_ index: Int) -> ChapterLayout? { layouts[index] }

    // MARK: Geometry

    /// Text block size for the current page size and type. Line length is capped near
    /// 65 characters, which readers rate easiest, so iPad pages get wide margins.
    var textFrame: CGRect {
        let maxLine = CGFloat(settings.fontSize) * 31
        // Two pages need room at the spine as well as the outer edge.
        let side = max(twoUp ? 48 : 26, (pageSize.width - maxLine) / 2)
        let top = insets.top + 44
        let bottom = insets.bottom + 44
        return CGRect(x: side, y: top, width: max(100, pageSize.width - side * 2), height: max(100, pageSize.height - top - bottom))
    }

    func setGeometry(size: CGSize, insets: UIEdgeInsets) {
        guard size.width > 0 else { return }
        screenSize = size
        let two = settings.twoPages && settings.pageTurn != .scroll && size.width > size.height && size.width >= 1000
        let page = two ? CGSize(width: (size.width / 2).rounded(.down), height: size.height) : size
        guard page != pageSize || insets != self.insets || two != twoUp else { return }
        twoUp = two
        pageSize = page
        self.insets = insets
        relayout()
    }

    /// Re-checks one page or two after a setting changes.
    func updateGeometry() { setGeometry(size: screenSize, insets: insets) }

    /// Re-typesets every loaded chapter after a style or size change, keeping the reader on the same words.
    func relayout() {
        let key = "\(settings.fontSize)|\(settings.leading)|\(settings.typeface)|\(settings.justify)|\(settings.theme)|\(pageSize)"
        guard key != styleKey, pageSize.width > 0 else { return }
        styleKey = key
        let anchor = anchorCharacter()
        layouts = [:]
        for (index, chapter) in chapters { layouts[index] = makeLayout(chapter) }
        if let layout = layouts[position.chapter], position.page != BookPosition.opener {
            position.page = layout.page(containing: anchor)
        }
        layoutVersion += 1
    }

    /// Rebuilds the pages on screen after a change that doesn't move text (openers, footer).
    func refreshPages() {
        if position.page == BookPosition.opener, !settings.chapterCards { position.page = 0 }
        layoutVersion += 1
    }

    private func anchorCharacter() -> Int {
        guard let layout = layouts[position.chapter], position.page >= 0 else { return 0 }
        return layout.characterRange(page: position.page).location
    }

    private func makeLayout(_ chapter: BookChapter) -> ChapterLayout {
        let frame = textFrame
        let theme = settings.theme
        let setter = Typesetter(font: settings.typeface.font(size: settings.fontSize),
                                leading: settings.leading, justify: settings.justify,
                                color: theme.uiText, muted: UIColor(theme.muted),
                                maxImageSize: CGSize(width: frame.width, height: frame.height * 0.6),
                                images: images)
        return ChapterLayout(chapter: chapter, text: setter.typeset(chapter.body), textSize: frame.size)
    }

    // MARK: Loading

    func start() async {
        do {
            let manifest = try await client.book(entry)
            self.manifest = manifest
            var start = BookPosition(chapter: firstStoryChapter(manifest), page: BookPosition.opener)
            var progression = 0.0
            if let saved = progress.locator(entry.id), let index = manifest.toc.firstIndex(where: { $0.href == saved.href }) {
                start = BookPosition(chapter: index, page: 0)
                progression = saved.progression
                if let text = saved.text, !text.isEmpty {
                    resumeNote = ResumeNote(chapter: saved.title ?? manifest.toc[index].title, snippet: text, when: saved.updated)
                }
            }
            let layout = try await ensure(start.chapter)
            if start.page == 0 {
                start.page = progression <= 0 && layout.chapter.opener != nil && settings.chapterCards
                    ? BookPosition.opener
                    : layout.page(containing: Int(Double(layout.length) * progression))
            } else if layout.chapter.opener == nil || !settings.chapterCards {
                start.page = 0
            }
            position = start
            state = .ready
            didShow(start)
        } catch {
            state = .failed(MeleteClient.describe(error))
        }
    }

    /// Skips front matter on a first open: readers expect the story, not the copyright page.
    /// A new book opens on its story, not on the pages before it.
    private func firstStoryChapter(_ manifest: BookManifest) -> Int {
        let frontMatter: Set = ["front matter", "contents", "table of contents", "copyright", "title page", "dedication",
                                "acknowledgments", "acknowledgements", "map", "maps"]
        return manifest.toc.firstIndex { chapter in
            let title = chapter.title.lowercased()
            return !frontMatter.contains(title) && !title.hasPrefix("also by")
        } ?? 0
    }

    @discardableResult
    func ensure(_ index: Int) async throws -> ChapterLayout {
        if let layout = layouts[index] { return layout }
        let chapter: BookChapter
        if let loaded = chapters[index] {
            chapter = loaded
        } else if let task = inFlight[index] {
            chapter = try await task.value
        } else {
            guard let manifest, manifest.toc.indices.contains(index) else { throw URLError(.fileDoesNotExist) }
            let toc = manifest.toc[index]
            let client = client, entry = entry
            let task = Task { () throws -> BookChapter in
                let content = try await client.chapter(entry, toc)
                return BookChapter.make(index: index, toc: toc, content: content)
            }
            inFlight[index] = task
            defer { inFlight[index] = nil }
            chapter = try await task.value
            await loadImages(for: chapter)
            chapters[index] = chapter
        }
        if let layout = layouts[index] { return layout }
        let layout = makeLayout(chapter)
        layouts[index] = layout
        return layout
    }

    private func loadImages(for chapter: BookChapter) async {
        for block in chapter.body where block.t == "img" {
            guard let src = block.src, images[src] == nil else { continue }
            if let image = try? await ImageStore.shared.image(client.url(for: entry, src), maxPixel: 1400, client: client) {
                images[src] = image
            }
        }
    }

    private func prefetch(around index: Int) {
        for i in [index + 1, index - 1] where i >= 0 && i < chapterCount && layouts[i] == nil {
            Task { try? await ensure(i) }
        }
    }

    // MARK: Page order

    func firstPage(of index: Int) -> Int {
        (layouts[index]?.chapter.opener != nil && settings.chapterCards) ? BookPosition.opener : 0
    }

    func after(_ p: BookPosition) -> BookPosition? {
        if p.chapter >= chapterCount { return nil }
        if let layout = layouts[p.chapter], p.page < layout.pageCount - 1 { return BookPosition(chapter: p.chapter, page: p.page + 1) }
        let next = p.chapter + 1
        if next == chapterCount { return BookPosition(chapter: next, page: 0) }
        guard layouts[next] != nil else { prefetch(around: p.chapter); return nil }
        return BookPosition(chapter: next, page: firstPage(of: next))
    }

    func before(_ p: BookPosition) -> BookPosition? {
        if p.chapter >= chapterCount {
            guard let layout = layouts[chapterCount - 1] else { return nil }
            return BookPosition(chapter: chapterCount - 1, page: layout.pageCount - 1)
        }
        if p.page > firstPage(of: p.chapter) { return BookPosition(chapter: p.chapter, page: p.page - 1) }
        let previous = p.chapter - 1
        guard previous >= 0 else { return nil }
        guard let layout = layouts[previous] else { prefetch(around: p.chapter); return nil }
        return BookPosition(chapter: previous, page: layout.pageCount - 1)
    }

    // MARK: Moving

    /// Called when a page has settled on screen.
    func didShow(_ p: BookPosition) {
        let previous = position
        let seconds = Date.now.timeIntervalSince(shownAt)
        if previous.page >= 0, let layout = layouts[previous.chapter], previous != p {
            progress.observePage(words: layout.words(page: previous.page), seconds: seconds)
        }
        shownAt = .now
        position = p
        prefetch(around: p.chapter)
        if previous.chapter != p.chapter || !Ambience.shared.isRunning { updateAmbience() }
        save()
    }

    func jump(to p: BookPosition, remember: Bool = true) {
        if remember, returnPoint == nil, p.chapter != position.chapter { returnPoint = position }
        position = p
        jumpVersion += 1
        didShow(p)
    }

    func jump(chapter index: Int) async {
        guard (try? await ensure(index)) != nil else { return }
        jump(to: BookPosition(chapter: index, page: firstPage(of: index)))
    }

    /// Jump to a fraction of the whole book, as the scrubber does.
    func jump(fraction: Double) async {
        guard let manifest else { return }
        var words = 0
        let target = Int(Double(totalWords) * fraction)
        for (i, chapter) in manifest.toc.enumerated() {
            if words + chapter.words >= target || i == manifest.toc.count - 1 {
                guard let layout = try? await ensure(i) else { return }
                let inside = Double(target - words) / Double(max(chapter.words, 1))
                let page = layout.page(containing: Int(Double(layout.length) * min(max(inside, 0), 1)))
                jump(to: BookPosition(chapter: i, page: page))
                return
            }
            words += chapter.words
        }
    }

    func goBack() {
        guard let back = returnPoint else { return }
        returnPoint = nil
        jump(to: back, remember: false)
    }

    func clearReturnPoint() { returnPoint = nil }

    // MARK: Ambience

    func updateAmbience() {
        guard settings.ambientSound, position.chapter < chapterCount, let chapter = chapters[position.chapter] else {
            Ambience.shared.stop()
            return
        }
        Ambience.shared.play(chapter.mood, volume: settings.ambientVolume)
    }

    var mood: Mood { chapters[position.chapter]?.mood ?? .calm }

    // MARK: Progress

    func wordsBefore(chapter index: Int) -> Int {
        manifest?.toc.prefix(index).reduce(0) { $0 + $1.words } ?? 0
    }

    func fraction(_ p: BookPosition) -> Double {
        guard let manifest else { return 0 }
        if p.chapter >= manifest.toc.count { return 1 }
        var inside = 0.0
        if let layout = layouts[p.chapter], p.page >= 0, layout.length > 0 {
            inside = Double(layout.characterRange(page: p.page).location) / Double(layout.length)
        }
        return (Double(wordsBefore(chapter: p.chapter)) + inside * Double(manifest.toc[p.chapter].words)) / Double(max(totalWords, 1))
    }

    func minutesLeftInChapter(_ p: BookPosition) -> Double? {
        guard let layout = layouts[p.chapter] else { return nil }
        return Double(layout.wordsRemaining(from: max(p.page, 0))) / progress.wordsPerMinute
    }

    func minutesLeftInBook(_ p: BookPosition) -> Double {
        Double(totalWords) * (1 - fraction(p)) / progress.wordsPerMinute
    }

    private func save() {
        guard let manifest, position.chapter <= manifest.toc.count else { return }
        let isEnd = position.chapter >= manifest.toc.count
        let toc = manifest.toc[min(position.chapter, manifest.toc.count - 1)]
        var progression = isEnd ? 1.0 : 0.0
        var snippet: String?
        if !isEnd, let layout = layouts[position.chapter], position.page >= 0, layout.length > 0 {
            let start = layout.characterRange(page: position.page).location
            progression = Double(start) / Double(layout.length)
            snippet = lastWords(before: start, in: layout)
        }
        progress.save(entry.id, Locator(href: toc.href, progression: progression, totalProgression: fraction(position),
                                         title: chapters[position.chapter]?.displayTitle ?? toc.title, text: snippet))
    }

    private func lastWords(before index: Int, in layout: ChapterLayout) -> String? {
        ResumeSnippet.text(layout.storage.string as NSString, before: index)
    }
}

/// The last sentence or two before a position, for "where you left off".
nonisolated enum ResumeSnippet {
    /// A page can break inside a hyphenated word, so the snippet runs on to the end of that word.
    static func text(_ text: NSString, before index: Int) -> String? {
        guard index > 0 else { return nil }
        let isLetter = { (i: Int) -> Bool in
            guard i >= 0, i < text.length, let scalar = UnicodeScalar(text.character(at: i)) else { return false }
            return CharacterSet.letters.contains(scalar)
        }
        var end = index
        // Only when the page broke inside a word: a page that starts on a new word adds nothing.
        if isLetter(index - 1) {
            while end < index + 40, isLetter(end) { end += 1 }
        }
        let start = max(0, index - 260)
        var slice = text.substring(with: NSRange(location: start, length: end - start))
        if start > 0, let cut = slice.firstIndex(where: { ".!?”\n".contains($0) }) {
            slice = String(slice[slice.index(after: cut)...])
        }
        let trimmed = slice.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
