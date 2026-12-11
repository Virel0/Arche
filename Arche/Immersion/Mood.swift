import SwiftUI

/// The feeling of a chapter or scene. Melete's mood model (docs/BOOKS.md) will tag these;
/// until then `MoodEstimate` guesses from the chapter's own words, on the device.
nonisolated enum Mood: String, CaseIterable, Codable, Sendable {
    case calm, mist, rain, hearth, tense, dark

    var name: String {
        switch self {
        case .calm: "Calm"
        case .mist: "Mist"
        case .rain: "Rain"
        case .hearth: "Hearth"
        case .tense: "Tense"
        case .dark: "Dark"
        }
    }

    /// The colour the edges of the page lean towards. Only used on Dusk and Night,
    /// where it reads as light in the room rather than a tinted page.
    var glow: Color {
        switch self {
        case .calm: Color(hex: 0x3A3326)
        case .mist: Color(hex: 0x2A3340)
        case .rain: Color(hex: 0x1E2A36)
        case .hearth: Color(hex: 0x4A2C14)
        case .tense: Color(hex: 0x3A1616)
        case .dark: Color(hex: 0x0E0E16)
        }
    }

    /// Mix of the ambience voices, 0…1 each: room, wind, rain, fire, drone.
    var mix: Ambience.Mix {
        switch self {
        case .calm: .init(room: 0.8, wind: 0.15, rain: 0, fire: 0, drone: 0)
        case .mist: .init(room: 0.3, wind: 0.9, rain: 0, fire: 0, drone: 0.1)
        case .rain: .init(room: 0.2, wind: 0.25, rain: 0.9, fire: 0, drone: 0)
        case .hearth: .init(room: 0.4, wind: 0.1, rain: 0, fire: 0.9, drone: 0)
        case .tense: .init(room: 0.2, wind: 0.35, rain: 0, fire: 0, drone: 0.8)
        case .dark: .init(room: 0.5, wind: 0.4, rain: 0, fire: 0, drone: 0.45)
        }
    }
}

nonisolated enum MoodEstimate {
    private static let lexicon: [Mood: Set<String>] = [
        .mist: ["mist", "mists", "fog", "foggy", "haze", "wind", "winds", "breeze"],
        .rain: ["rain", "raining", "rained", "storm", "storms", "drizzle", "thunder", "downpour", "wet", "drenched"],
        .hearth: ["fire", "hearth", "fireplace", "forge", "candle", "candles", "kitchen", "tea", "warmth", "inn", "tavern", "laughed"],
        .tense: ["blood", "bloody", "scream", "screamed", "kill", "killed", "sword", "battle", "fight", "fought", "attack",
                 "attacked", "dead", "death", "dying", "knife", "dagger", "fear", "terror", "panic", "army", "soldiers"],
        .dark: ["dark", "darkness", "shadow", "shadows", "night", "black", "gloom", "silent", "silence", "cold"],
    ]

    /// Picks the mood whose words are densest in the text. Needs a clear signal
    /// (a few per thousand words) before it moves away from Calm.
    nonisolated static func estimate(_ text: String) -> Mood {
        var counts: [Mood: Int] = [:]
        var total = 0
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, range, _, _ in
            total += 1
            let word = text[range].lowercased()
            for (mood, words) in lexicon where words.contains(word) {
                counts[mood, default: 0] += 1
            }
        }
        guard total > 0 else { return .calm }
        // Tense words carry more weight: they are rarer and change the feel the most.
        let scored = counts.map { mood, count in (mood, Double(count) * (mood == .tense ? 1.4 : 1) / Double(total) * 1000) }
        guard let best = scored.max(by: { $0.1 < $1.1 }), best.1 >= 2.5 else { return .calm }
        return best.0
    }
}
