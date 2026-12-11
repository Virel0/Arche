import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct ArcheWidgets: WidgetBundle {
    var body: some Widget {
        ListenLiveActivity()
    }
}

/// Listen on the Lock Screen and in the Dynamic Island: the book, the chapter, how far
/// through, and play or pause. Quiet, like the reader: dark paper, one accent.
struct ListenLiveActivity: Widget {
    private static let paper = Color(red: 0.08, green: 0.07, blue: 0.07)
    private static let ink = Color(red: 0.93, green: 0.92, blue: 0.89)
    private static let accent = Color(red: 0.851, green: 0.698, blue: 0.435)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ListenAttributes.self) { context in
            HStack(spacing: 14) {
                Image(systemName: "book.closed.fill")
                    .font(.title2)
                    .foregroundStyle(Self.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(context.attributes.title)
                        .font(.headline)
                        .foregroundStyle(Self.ink)
                        .lineLimit(1)
                    Text(detail(context.state))
                        .font(.subheadline)
                        .foregroundStyle(Self.ink.opacity(0.7))
                        .lineLimit(1)
                    ProgressView(value: context.state.fraction)
                        .tint(Self.accent)
                        .accessibilityLabel("\(Int(context.state.fraction * 100)) percent through the book")
                }
                playButton(context.state.isPlaying)
            }
            .padding(16)
            .activityBackgroundTint(Self.paper)
            .activitySystemActionForegroundColor(Self.ink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "book.closed.fill").foregroundStyle(Self.accent).accessibilityHidden(true)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    playButton(context.state.isPlaying)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.title).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(detail(context.state)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        ProgressView(value: context.state.fraction).tint(Self.accent)
                    }
                }
            } compactLeading: {
                Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                    .foregroundStyle(Self.accent)
            } compactTrailing: {
                Text("\(Int(context.state.fraction * 100))%").font(.caption2).monospacedDigit()
            } minimal: {
                Image(systemName: "book.closed.fill").foregroundStyle(Self.accent)
            }
        }
    }

    private func detail(_ state: ListenAttributes.ContentState) -> String {
        guard let minutes = state.minutesLeft else { return state.chapter }
        let left = minutes < 60 ? "\(minutes) min left" : "\(minutes / 60) h \(minutes % 60) min left"
        return "\(state.chapter) · \(left)"
    }

    private func playButton(_ playing: Bool) -> some View {
        Button(intent: ToggleListeningIntent()) {
            Image(systemName: playing ? "pause.fill" : "play.fill")
                .font(.title3)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Self.ink)
        .accessibilityLabel(playing ? "Pause" : "Play")
    }
}
