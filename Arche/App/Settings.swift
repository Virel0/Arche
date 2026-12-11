import SwiftUI
import Observation

/// Reader preferences. One object, saved to UserDefaults as each value changes.
@Observable
final class ReaderSettings {
    enum PageTurn: String, CaseIterable, Identifiable, Codable {
        case curl, slide, scroll
        var id: String { rawValue }
        var name: String { switch self { case .curl: "Curl"; case .slide: "Slide"; case .scroll: "Scroll" } }
    }

    enum Typeface: String, CaseIterable, Identifiable, Codable {
        case charter, newYork, iowan, system
        var id: String { rawValue }
        var name: String {
            switch self {
            case .charter: "Charter"
            case .newYork: "New York"
            case .iowan: "Iowan"
            case .system: "San Francisco"
            }
        }

        func font(size: CGFloat) -> UIFont {
            switch self {
            case .charter: UIFont(name: "Charter-Roman", size: size) ?? .systemFont(ofSize: size)
            case .iowan: UIFont(name: "IowanOldStyle-Roman", size: size) ?? .systemFont(ofSize: size)
            case .newYork:
                UIFont.systemFont(ofSize: size).fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? .systemFont(ofSize: size)
            case .system: .systemFont(ofSize: size)
            }
        }
    }

    enum MangaMode: String, CaseIterable, Identifiable, Codable {
        case pages, panels, strip
        var id: String { rawValue }
        var name: String { switch self { case .pages: "Pages"; case .panels: "Panels"; case .strip: "Strip" } }
        var detail: String {
            switch self {
            case .pages: "The page as printed. Pinch to zoom."
            case .panels: "One panel at a time, in reading order. The camera moves between them."
            case .strip: "Pages in one vertical scroll, like a webtoon."
            }
        }
    }

    enum PageFilter: String, CaseIterable, Identifiable, Codable {
        case none, warm, dim
        var id: String { rawValue }
        var name: String { switch self { case .none: "Off"; case .warm: "Warm"; case .dim: "Dim" } }
        /// A wash laid over the page. Off by default: the artwork as drawn comes first.
        var overlay: UIColor? {
            switch self {
            case .none: nil
            case .warm: UIColor(red: 1, green: 0.62, blue: 0.25, alpha: 0.13)
            case .dim: UIColor(white: 0, alpha: 0.35)
            }
        }
    }

    enum PanelMove: String, CaseIterable, Identifiable, Codable {
        case glide, fade, cut
        var id: String { rawValue }
        var name: String { switch self { case .glide: "Glide"; case .fade: "Fade"; case .cut: "Cut" } }
    }

    // Books
    var theme: PageTheme = .night { didSet { save() } }
    var fontSize: Double = 19 { didSet { save() } }
    /// Ragged right by default on phones: a narrow justified column opens wide gaps between words.
    var leading: Double = 1.5 { didSet { save() } }
    var typeface: Typeface = .charter { didSet { save() } }
    var justify: Bool = UIDevice.current.userInterfaceIdiom == .pad { didSet { save() } }
    var pageTurn: PageTurn = .curl { didSet { save() } }
    var chapterCards: Bool = true { didSet { save() } }
    var atmosphere: Bool = true { didSet { save() } }
    var showTimeLeft: Bool = true { didSet { save() } }
    /// Two pages side by side when an iPad is held sideways, like Apple Books.
    var twoPages: Bool = true { didSet { save() } }
    /// Apple Books' Line Guide: everything but the current line is dimmed; taps move the line.
    var lineGuide: Bool = false { didSet { save() } }

    /// Read-aloud voices, by identifier. nil narrator: the best voice installed. nil dialogue:
    /// the narrator reads the speech too.
    var narratorVoice: String? { didSet { save() } }
    var dialogueVoice: String? { didSet { save() } }

    // Sound (shared by books and manga)
    var ambientSound: Bool = false { didSet { save() } }
    var ambientVolume: Double = 0.4 { didSet { save() } }

    // Manga
    var mangaMode: MangaMode = .pages { didSet { save() } }
    var panelMove: PanelMove = .glide { didSet { save() } }
    var spreads: Bool = true { didSet { save() } }
    var matchMargins: Bool = true { didSet { save() } }
    var trimMargins: Bool = false { didSet { save() } }
    var pageFilter: PageFilter = .none { didSet { save() } }
    /// With the Night theme, white manga pages are dimmed too, so they don't glare in the dark.
    var dimWithNight: Bool = true { didSet { save() } }
    /// Strip mode stops on page edges for printed manga. Webtoons, drawn as one long strip,
    /// never snap.
    var stripSnap: Bool = true { didSet { save() } }
    /// Off by default: evidence that haptics help comics is thin, so readers opt in.
    var haptics: Bool = false { didSet { save() } }
    var autoPace: Double = 1 { didSet { save() } }

    /// The wash over manga pages: the reader's own filter, or Dim when the Night theme is on.
    var mangaOverlay: UIColor? {
        if let chosen = pageFilter.overlay { return chosen }
        return dimWithNight && theme == .night ? PageFilter.dim.overlay : nil
    }

    private var loading = false
    private static let key = "arche.settings"
    private static let focusKey = "arche.focus.prior"

    /// The one instance the app and its Focus filter share.
    static let shared = ReaderSettings()

    private struct FocusPrior: Codable { var theme: PageTheme; var ambientSound: Bool }

    /// Applies a Focus filter's choices, remembering what the reader had. With no values (the
    /// Focus ended) it restores them.
    func applyFocus(theme: PageTheme?, ambientSound: Bool?) {
        let defaults = UserDefaults.standard
        if theme == nil, ambientSound == nil {
            if let data = defaults.data(forKey: Self.focusKey),
               let prior = try? JSONDecoder().decode(FocusPrior.self, from: data) {
                self.theme = prior.theme
                self.ambientSound = prior.ambientSound
            }
            defaults.removeObject(forKey: Self.focusKey)
            return
        }
        if defaults.data(forKey: Self.focusKey) == nil,
           let data = try? JSONEncoder().encode(FocusPrior(theme: self.theme, ambientSound: self.ambientSound)) {
            defaults.set(data, forKey: Self.focusKey)
        }
        if let theme { self.theme = theme }
        if let ambientSound { self.ambientSound = ambientSound }
    }

    init() { load() }

    private struct Stored: Codable {
        var theme: PageTheme?, fontSize: Double?, leading: Double?, typeface: Typeface?, justify: Bool?
        var pageTurn: PageTurn?, chapterCards: Bool?, atmosphere: Bool?, showTimeLeft: Bool?
        var ambientSound: Bool?, ambientVolume: Double?
        var mangaMode: MangaMode?, panelMove: PanelMove?, spreads: Bool?, matchMargins: Bool?, haptics: Bool?, autoPace: Double?
        var trimMargins: Bool?, pageFilter: PageFilter?
        var twoPages: Bool?, lineGuide: Bool?, dimWithNight: Bool?, stripSnap: Bool?
        var narratorVoice: String?, dialogueVoice: String?
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.key),
              let s = try? JSONDecoder().decode(Stored.self, from: data) else { return }
        loading = true
        defer { loading = false }
        theme = s.theme ?? theme; fontSize = s.fontSize ?? fontSize; leading = s.leading ?? leading
        typeface = s.typeface ?? typeface; justify = s.justify ?? justify; pageTurn = s.pageTurn ?? pageTurn
        chapterCards = s.chapterCards ?? chapterCards; atmosphere = s.atmosphere ?? atmosphere
        showTimeLeft = s.showTimeLeft ?? showTimeLeft; ambientSound = s.ambientSound ?? ambientSound
        ambientVolume = s.ambientVolume ?? ambientVolume; mangaMode = s.mangaMode ?? mangaMode
        panelMove = s.panelMove ?? panelMove; spreads = s.spreads ?? spreads
        matchMargins = s.matchMargins ?? matchMargins; haptics = s.haptics ?? haptics; autoPace = s.autoPace ?? autoPace
        trimMargins = s.trimMargins ?? trimMargins; pageFilter = s.pageFilter ?? pageFilter
        twoPages = s.twoPages ?? twoPages; lineGuide = s.lineGuide ?? lineGuide
        dimWithNight = s.dimWithNight ?? dimWithNight; stripSnap = s.stripSnap ?? stripSnap
        narratorVoice = s.narratorVoice; dialogueVoice = s.dialogueVoice
    }

    private func save() {
        guard !loading else { return }
        let s = Stored(theme: theme, fontSize: fontSize, leading: leading, typeface: typeface, justify: justify,
                       pageTurn: pageTurn, chapterCards: chapterCards, atmosphere: atmosphere, showTimeLeft: showTimeLeft,
                       ambientSound: ambientSound, ambientVolume: ambientVolume, mangaMode: mangaMode, panelMove: panelMove,
                       spreads: spreads, matchMargins: matchMargins, haptics: haptics, autoPace: autoPace,
                       trimMargins: trimMargins, pageFilter: pageFilter,
                       twoPages: twoPages, lineGuide: lineGuide, dimWithNight: dimWithNight, stripSnap: stripSnap,
                       narratorVoice: narratorVoice, dialogueVoice: dialogueVoice)
        if let data = try? JSONEncoder().encode(s) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}

/// Where the reader is in each publication, plus their measured reading speed.
/// On a real server this syncs to Melete (and KOReader) as Readium Locators.
@Observable
final class ProgressStore {
    private(set) var locators: [String: Locator] = [:]
    /// Words per minute, learned from how fast this reader actually turns pages.
    private(set) var wordsPerMinute: Double = 250
    /// Seconds per manga page, learned the same way.
    private(set) var secondsPerPage: Double = 20

    private static let key = "arche.progress"
    private static let speedKey = "arche.speed"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([String: Locator].self, from: data) {
            locators = saved
        }
        if let speed = UserDefaults.standard.dictionary(forKey: Self.speedKey) {
            wordsPerMinute = speed["wpm"] as? Double ?? wordsPerMinute
            secondsPerPage = speed["spp"] as? Double ?? secondsPerPage
        }
    }

    func locator(_ id: String) -> Locator? { locators[id] }

    func save(_ id: String, _ locator: Locator) {
        locators[id] = locator
        if let data = try? JSONEncoder().encode(locators) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    /// The publication read most recently.
    var lastRead: (id: String, locator: Locator)? {
        locators.max { $0.value.updated < $1.value.updated }.map { ($0.key, $0.value) }
    }

    /// Feed one observed page: how many words it had and how long the reader stayed.
    /// Ignores skims (too fast) and pauses (too slow), then moves the estimate a little.
    func observePage(words: Int, seconds: Double) {
        guard words > 40, seconds > 2 else { return }
        let wpm = Double(words) / (seconds / 60)
        guard (80...900).contains(wpm) else { return }
        wordsPerMinute = wordsPerMinute * 0.9 + wpm * 0.1
        persistSpeed()
    }

    func observeMangaPage(seconds: Double) {
        guard (2...120).contains(seconds) else { return }
        secondsPerPage = secondsPerPage * 0.9 + seconds * 0.1
        persistSpeed()
    }

    private func persistSpeed() {
        UserDefaults.standard.set(["wpm": wordsPerMinute, "spp": secondsPerPage], forKey: Self.speedKey)
    }
}

enum TimeText {
    /// "Under a minute", "12 min", "1 h 5 min".
    static func minutes(_ value: Double) -> String {
        let m = Int(value.rounded())
        if m < 1 { return "Under a minute" }
        if m < 60 { return "\(m) min" }
        let h = m / 60, rest = m % 60
        return rest == 0 ? "\(h) h" : "\(h) h \(rest) min"
    }
}
