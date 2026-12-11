import AppIntents

/// A Focus filter. Add Arche to a Focus (a "Reading" Focus, say) in Settings, choose a page
/// theme and whether ambient sound plays, and Arche switches to them while that Focus is on,
/// then puts back what you had when it ends.
struct ReadingFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Set how Arche reads"
    static let description: IntentDescription? = "Choose a page theme and ambient sound for while this Focus is on."

    @Parameter(title: "Page theme")
    var theme: FocusTheme?

    @Parameter(title: "Ambient sound")
    var ambientSound: Bool?

    init() {}

    var displayRepresentation: DisplayRepresentation {
        var parts: [String] = []
        if let theme { parts.append("\(theme.rawValue.capitalized) theme") }
        if let ambientSound { parts.append(ambientSound ? "sound on" : "sound off") }
        return DisplayRepresentation(title: "Reading", subtitle: "\(parts.isEmpty ? "No changes" : parts.joined(separator: ", "))")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        // The system calls this when the Focus starts, and again with no values when it ends.
        ReaderSettings.shared.applyFocus(theme: theme?.pageTheme, ambientSound: ambientSound)
        return .result()
    }
}

nonisolated enum FocusTheme: String, AppEnum {
    case paper, day, dusk, night

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Page theme"
    static let caseDisplayRepresentations: [FocusTheme: DisplayRepresentation] = [
        .paper: "Paper", .day: "Day", .dusk: "Dusk", .night: "Night",
    ]

    var pageTheme: PageTheme { PageTheme(rawValue: rawValue) ?? .night }
}
