import ActivityKit
import AppIntents

/// The Listen Live Activity: the book being read aloud, on the Lock Screen and in the
/// Dynamic Island. Shared by the app (which starts and updates it) and the widget extension
/// (which draws it). Melete's narrated audiobooks will use the same activity.
nonisolated struct ListenAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var chapter: String
        /// How far through the book, 0 to 1.
        var fraction: Double
        var minutesLeft: Int?
        var isPlaying: Bool
    }

    var title: String
    var author: String
}

/// Play or pause from the Lock Screen. A Live Activity intent runs in the app, which sets
/// `ListenControl.toggle` while a book is open.
nonisolated struct ToggleListeningIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Play or pause reading aloud"

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        ListenControl.toggle?()
        return .result()
    }
}

@MainActor
enum ListenControl {
    static var toggle: (() -> Void)?
}
