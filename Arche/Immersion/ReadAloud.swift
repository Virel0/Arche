import AVFoundation
import Observation

/// Reads the page aloud with the device's voice and reports which word is being spoken.
/// This stands in for Melete's Whisper-aligned audiobooks: same highlight, same
/// page-following, but the voice will be the narrator's once alignment exists.
@Observable
final class ReadAloud: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var isSpeaking = false
    /// The range being spoken, in the coordinates of the text passed to `speak`.
    private(set) var spokenRange: NSRange?
    var rate: Float = AVSpeechUtteranceDefaultSpeechRate

    @ObservationIgnored private let synth = AVSpeechSynthesizer()
    @ObservationIgnored private var onFinish: (() -> Void)?
    /// Where each queued utterance starts in the chapter, so its words can be highlighted.
    @ObservationIgnored private var offsets: [ObjectIdentifier: Int] = [:]
    @ObservationIgnored private var last: AVSpeechUtterance?

    override init() {
        super.init()
        synth.delegate = self
    }

    /// Speak `text`, whose first character is at `offset` in the chapter. With a `dialogue`
    /// voice, quoted speech is read in it and the narration in `narrator`.
    func speak(_ text: String, offset: Int, narrator: AVSpeechSynthesisVoice?, dialogue: AVSpeechSynthesisVoice? = nil,
               then: @escaping () -> Void) {
        synth.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        onFinish = then
        offsets = [:]
        let string = text as NSString
        let segments = dialogue == nil
            ? [SpeechSegments.Segment(range: NSRange(location: 0, length: string.length), isDialogue: false)]
            : SpeechSegments.split(string)
        var queued: [AVSpeechUtterance] = []
        for segment in segments {
            let part = string.substring(with: segment.range)
            guard part.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
            let utterance = AVSpeechUtterance(string: part)
            utterance.rate = rate
            utterance.voice = segment.isDialogue ? dialogue : narrator
            utterance.prefersAssistiveTechnologySettings = true
            offsets[ObjectIdentifier(utterance)] = offset + segment.range.location
            queued.append(utterance)
        }
        last = queued.last
        guard !queued.isEmpty else { then(); return }
        isSpeaking = true
        queued.forEach(synth.speak)
    }

    func stop() {
        onFinish = nil
        synth.stopSpeaking(at: .immediate)
        isSpeaking = false
        spokenRange = nil
        offsets = [:]
        last = nil
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange, utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            guard let base = self.offsets[id] else { return }
            self.spokenRange = NSRange(location: characterRange.location + base, length: characterRange.length)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            // Only the page's last utterance moves on; the others hand over to the next voice.
            guard let last = self.last, ObjectIdentifier(last) == id else { return }
            let next = self.onFinish
            self.spokenRange = nil
            if let next { next() } else { self.isSpeaking = false }
        }
    }
}
