import AVFoundation

/// Narration and quoted speech, so dialogue can be read in its own voice. A step towards
/// one voice per character, which needs Melete to say who speaks each line.
nonisolated enum SpeechSegments {
    struct Segment: Equatable {
        let range: NSRange
        let isDialogue: Bool
    }

    /// Splits text at quotation marks (“…” or "…"). The marks stay with the speech. Fiction
    /// leaves a quote open when speech runs on into the next paragraph, so speech also ends at
    /// a line break.
    static func split(_ text: NSString) -> [Segment] {
        var out: [Segment] = []
        var start = 0
        var inQuote = false
        func close(at end: Int, dialogue: Bool) {
            if end > start { out.append(Segment(range: NSRange(location: start, length: end - start), isDialogue: dialogue)) }
            start = end
        }
        for i in 0..<text.length {
            let c = text.character(at: i)
            switch c {
            case 0x201C where !inQuote, 0x22 where !inQuote:       // “ or " opens
                close(at: i, dialogue: false)
                inQuote = true
            case 0x201D where inQuote, 0x22 where inQuote:          // ” or " closes
                close(at: i + 1, dialogue: true)
                inQuote = false
            case 0x0A where inQuote:                                // speech runs to the paragraph's end
                close(at: i, dialogue: true)
                inQuote = false
            default:
                break
            }
        }
        close(at: text.length, dialogue: inQuote)
        return out
    }
}

/// The device's voices for a language, best first. Premium and Enhanced voices sound far more
/// natural than the defaults; people download them in Settings › Accessibility › Read & Speak.
enum VoiceChoice {
    static func available(language: String = AVSpeechSynthesisVoice.currentLanguageCode()) -> [AVSpeechSynthesisVoice] {
        let prefix = String(language.prefix(2))
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(prefix) && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .sorted { $0.quality.rawValue != $1.quality.rawValue ? $0.quality.rawValue > $1.quality.rawValue : $0.name < $1.name }
    }

    /// The chosen voice if it is still installed, else the best one there is.
    static func voice(_ identifier: String?) -> AVSpeechSynthesisVoice? {
        if let identifier, let chosen = AVSpeechSynthesisVoice(identifier: identifier) { return chosen }
        return available().first
    }

    static func label(_ voice: AVSpeechSynthesisVoice) -> String {
        switch voice.quality {
        case .premium: "\(voice.name) (Premium)"
        case .enhanced: "\(voice.name) (Enhanced)"
        default: voice.name
        }
    }
}
