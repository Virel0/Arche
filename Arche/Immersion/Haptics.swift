import CoreHaptics
import UIKit

/// Haptics for manga. Opt-in, and only on moments that land: a splash panel, the
/// last page of a volume. Melete's sound-effect tags will mark real impacts later.
final class Haptics {
    static let shared = Haptics()
    private var engine: CHHapticEngine?
    private let tick = UISelectionFeedbackGenerator()

    private init() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        engine = try? CHHapticEngine()
        // CoreHaptics calls this on its own queue; a main-actor closure would trap there.
        engine?.resetHandler = { @Sendable [weak self] in
            Task { @MainActor in try? self?.engine?.start() }
        }
        try? engine?.start()
    }

    /// A barely-there tick, for moving between panels.
    func panel() { tick.selectionChanged() }

    /// A heavy thump that decays: a big hit, a full-page reveal.
    func impact(strength: Float = 1) {
        guard let engine else {
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: CGFloat(strength))
            return
        }
        let sharp = CHHapticEvent(eventType: .hapticTransient, parameters: [
            .init(parameterID: .hapticIntensity, value: strength),
            .init(parameterID: .hapticSharpness, value: 0.7),
        ], relativeTime: 0)
        let rumble = CHHapticEvent(eventType: .hapticContinuous, parameters: [
            .init(parameterID: .hapticIntensity, value: strength * 0.6),
            .init(parameterID: .hapticSharpness, value: 0.1),
        ], relativeTime: 0.02, duration: 0.35)
        let fade = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: 0.02, value: 1), .init(relativeTime: 0.37, value: 0),
        ], relativeTime: 0)
        if let pattern = try? CHHapticPattern(events: [sharp, rumble], parameterCurves: [fade]),
           let player = try? engine.makePlayer(with: pattern) {
            try? player.start(atTime: CHHapticTimeImmediate)
        }
    }
}
