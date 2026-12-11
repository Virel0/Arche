import ActivityKit
import os

/// Starts, updates and ends the Listen Live Activity while a book is read aloud.
/// Live Activities can be turned off in Settings; then this quietly does nothing.
final class ListenActivityController {
    static let shared = ListenActivityController()
    /// Only the id is kept: `Activity` isn't Sendable, so updates find it again off the main actor.
    private var activityID: String?

    func show(title: String, author: String, state: ListenAttributes.ContentState) {
        let content = ActivityContent(state: state, staleDate: nil)
        if let activityID {
            Task.detached { await Self.update(activityID, content) }
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        do {
            activityID = try Activity.request(attributes: ListenAttributes(title: title, author: author), content: content).id
        } catch {
            Logger(subsystem: "app.arche", category: "listen").error("Live Activity didn't start: \(error.localizedDescription)")
        }
    }

    func end() {
        guard let activityID else { return }
        self.activityID = nil
        Task.detached { await Self.end(activityID) }
    }

    nonisolated private static func update(_ id: String, _ content: ActivityContent<ListenAttributes.ContentState>) async {
        for activity in Activity<ListenAttributes>.activities where activity.id == id {
            await activity.update(content)
        }
    }

    nonisolated private static func end(_ id: String) async {
        for activity in Activity<ListenAttributes>.activities where activity.id == id {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
