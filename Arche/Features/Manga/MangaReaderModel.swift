import SwiftUI
import Observation

@Observable
final class MangaReaderModel {
    enum State: Equatable { case loading, ready, notPrepared, failed(String) }

    let entry: LibraryEntry
    let client: MeleteClient
    private let settings: ReaderSettings
    private let progress: ProgressStore

    private(set) var manifest: DivinaManifest?
    private(set) var state: State = .loading
    /// The page being read (in pages mode, the first page of the spread on screen).
    private(set) var page = 0
    /// The panel on screen in panels mode; -1 means the whole page, shown before its panels.
    var panel = -1
    /// Bumped when the page changes from outside the pager (slider, chapters), so it jumps.
    private(set) var jumpVersion = 0
    /// A chapter name to show briefly when a new chapter starts.
    private(set) var chapterBanner: String?
    /// Shift two-page spreads by one page, for volumes whose spreads come out misaligned.
    var spreadOffset = false { didSet { jumpVersion += 1 } }

    @ObservationIgnored private var analyses: [Int: PageAnalysis] = [:]
    private(set) var analysisVersion = 0
    @ObservationIgnored private var shownAt = Date.now

    init(entry: LibraryEntry, client: MeleteClient, settings: ReaderSettings, progress: ProgressStore) {
        self.entry = entry
        self.client = client
        self.settings = settings
        self.progress = progress
    }

    var pageCount: Int { manifest?.readingOrder.count ?? 0 }

    /// Width over height of a usual page in this volume (the median, so spreads don't count).
    var typicalAspect: CGFloat {
        let aspects = (manifest?.readingOrder ?? []).map(\.aspect).sorted()
        guard !aspects.isEmpty else { return 2.0 / 3.0 }
        return aspects[aspects.count / 2]
    }

    /// Webtoons are drawn as long vertical strips: pages far taller than a printed page.
    var isWebtoon: Bool { typicalAspect < 0.45 }
    var rightToLeft: Bool { manifest?.isRightToLeft ?? true }

    func url(_ index: Int) -> URL? {
        guard let href = manifest?.readingOrder[safe: index]?.href else { return nil }
        return client.url(for: entry, href)
    }

    func start() async {
        do {
            let manifest = try await client.divina(entry)
            self.manifest = manifest
            guard manifest.metadata.prepared != false, manifest.readingOrder.first?.href != nil else {
                state = .notPrepared
                return
            }
            if let saved = progress.locator(entry.id),
               let index = manifest.readingOrder.firstIndex(where: { $0.href == saved.href }) {
                page = index
            }
            state = .ready
            shownAt = .now
            save()
        } catch {
            state = .failed(MeleteClient.describe(error))
        }
    }

    // MARK: Images and analysis

    func image(_ index: Int, maxPixel: CGFloat = 2000) async -> UIImage? {
        guard let url = url(index) else { return nil }
        return try? await ImageStore.shared.image(url, maxPixel: maxPixel, client: client)
    }

    func analysis(_ index: Int) -> PageAnalysis? { analyses[index] }

    func analyse(_ index: Int) async -> PageAnalysis? {
        if let done = analyses[index] { return done }
        guard let image = await image(index) else { return nil }
        let rtl = rightToLeft
        let result = await Task.detached(priority: .userInitiated) { PanelCutter.analyse(image, rightToLeft: rtl) }.value
        analyses[index] = result
        analysisVersion += 1
        return result
    }

    /// Loads and analyses the next few pages so turning never waits.
    func prefetch(from index: Int) {
        for i in index..<min(index + 4, pageCount) where analyses[i] == nil {
            Task { _ = await analyse(i) }
        }
    }

    // MARK: Spreads

    /// Pages grouped as they appear on screen. One page each, unless the screen is wide,
    /// where facing pages pair up. The cover and pages that are already double stand alone.
    func spreads(wide: Bool) -> [[Int]] {
        guard let manifest else { return [] }
        guard wide, settings.spreads else { return manifest.readingOrder.indices.map { [$0] } }
        return Self.pairPages(isDouble: manifest.readingOrder.map(\.isDouble), offset: spreadOffset)
    }

    /// Pairs pages into spreads: the cover alone, double pages alone, the rest two by two.
    /// `offset` shifts the pairing by one page, for volumes whose spreads come out misaligned.
    nonisolated static func pairPages(isDouble: [Bool], offset: Bool) -> [[Int]] {
        guard !isDouble.isEmpty else { return [] }
        var out: [[Int]] = [[0]]
        var i = 1
        var pending: Int?
        if offset, isDouble.count > 1 { out.append([1]); i = 2 }
        while i < isDouble.count {
            if isDouble[i] {
                if let left = pending { out.append([left]); pending = nil }
                out.append([i])
            } else if let left = pending {
                out.append([left, i])
                pending = nil
            } else {
                pending = i
            }
            i += 1
        }
        if let left = pending { out.append([left]) }
        return out
    }

    // MARK: Moving

    /// Called when a page has settled on screen.
    func didShow(page index: Int) {
        let seconds = Date.now.timeIntervalSince(shownAt)
        if index != page { progress.observeMangaPage(seconds: seconds) }
        let oldChapter = manifest?.chapter(containing: page)?.title
        shownAt = .now
        page = index
        prefetch(from: index)
        if let chapter = manifest?.chapter(containing: index), chapter.title != oldChapter, chapter.start == index {
            showBanner(chapter.title)
            updateAmbience()
        }
        save()
    }

    func jump(to index: Int) {
        let clamped = min(max(index, 0), max(pageCount - 1, 0))
        panel = -1
        didShow(page: clamped)
        jumpVersion += 1
    }

    private func showBanner(_ title: String) {
        withAnimation(Tokens.ui) { chapterBanner = title }
        Task {
            try? await Task.sleep(for: .seconds(2.2))
            withAnimation(.easeOut(duration: 0.6)) { if chapterBanner == title { chapterBanner = nil } }
        }
    }

    // MARK: Panels mode

    /// Next step in panels mode: the whole page first, then each panel, then the next page.
    func nextPanel() -> Bool {
        if panel < panelStops(page) - 1 {
            panel += 1
            return true
        }
        guard page < pageCount - 1 else { return false }
        didShow(page: page + 1)
        panel = -1
        return true
    }

    func previousPanel() -> Bool {
        if panel > -1 {
            panel -= 1
            return true
        }
        guard page > 0 else { return false }
        didShow(page: page - 1)
        panel = panelStops(page) - 1
        return true
    }

    /// Panel stops on a page. A page that is one panel filling it has none: stepping into
    /// it would show the same page again, and the tap would seem to do nothing.
    func panelStops(_ page: Int) -> Int {
        guard let panels = analyses[page]?.panels else { return 0 }
        if panels.count == 1, let r = panels.first, r.width * r.height >= 0.85 { return 0 }
        return panels.count
    }

    /// Splash panels (most of the page) are where the story hits hardest.
    var isSplashPanel: Bool {
        guard panel >= 0, let r = analyses[page]?.panels[safe: panel] else { return false }
        return r.width * r.height > 0.55 && (analyses[page]?.panels.count ?? 0) <= 2
    }

    /// How long autoplay holds a panel: longer for bigger panels, scaled by the reader's pace.
    var panelHold: Duration {
        let area: CGFloat
        if panel >= 0, let r = analyses[page]?.panels[safe: panel] { area = r.width * r.height } else { area = 0.35 }
        return .milliseconds(Int((1800 + 4200 * sqrt(Double(area))) / settings.autoPace))
    }

    // MARK: Ambience and progress

    /// Manga have no words to read a mood from yet, so the mood follows how dark the
    /// chapter's opening pages are. Melete's mood tags will replace this.
    var mood: Mood {
        guard let chapter = manifest?.chapter(containing: page) else { return .calm }
        let values = (chapter.start..<min(chapter.start + 4, pageCount)).compactMap { analyses[$0]?.brightness }
        guard !values.isEmpty else { return .calm }
        let mean = values.reduce(0, +) / CGFloat(values.count)
        return mean < 0.45 ? .dark : (mean < 0.6 ? .tense : .calm)
    }

    func updateAmbience() {
        guard settings.ambientSound, state == .ready else { Ambience.shared.stop(); return }
        Ambience.shared.play(mood, volume: settings.ambientVolume)
    }

    var minutesLeft: Double { Double(pageCount - page) * progress.secondsPerPage / 60 }

    private func save() {
        guard let manifest, let href = manifest.readingOrder[safe: page]?.href else { return }
        let total = pageCount > 1 ? Double(page) / Double(pageCount - 1) : 1
        progress.save(entry.id, Locator(href: href, progression: 0, totalProgression: total,
                                        title: manifest.chapter(containing: page)?.title, text: nil))
    }
}

extension Collection {
    subscript(safe index: Index) -> Element? { indices.contains(index) ? self[index] : nil }
}
