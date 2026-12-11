import AVFoundation
import os

/// Quiet generated soundscapes: room tone, wind, rain, fire, a low drone.
/// No music, no words, nothing timed to the text: Booktrack showed that synced
/// soundtracks distract. The mix only changes at chapter breaks, over several seconds.
/// Uses the .ambient audio session, so it honours the silent switch and mixes with other audio.
final class Ambience {
    nonisolated struct Mix: Sendable, Equatable {
        var room: Float, wind: Float, rain: Float, fire: Float, drone: Float
        static let silent = Mix(room: 0, wind: 0, rain: 0, fire: 0, drone: 0)
    }

    static let shared = Ambience()

    private let engine = AVAudioEngine()
    private let synth = NoiseSynth()
    private var node: AVAudioSourceNode?
    private(set) var isRunning = false

    func play(_ mood: Mood, volume: Double) {
        synth.setTarget(mood.mix, master: Float(volume))
        guard !isRunning else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            if node == nil {
                let format = engine.outputNode.inputFormat(forBus: 0)
                guard let mono = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 2) else { return }
                let synth = synth
                synth.sampleRate = Float(format.sampleRate)
                let source = synth.makeSourceNode(format: mono)
                engine.attach(source)
                engine.connect(source, to: engine.mainMixerNode, format: mono)
                node = source
            }
            try engine.start()
            isRunning = true
        } catch {
            Logger(subsystem: "app.arche", category: "ambience").error("Ambience failed to start: \(error.localizedDescription)")
        }
    }

    func setVolume(_ volume: Double) { synth.setMaster(Float(volume)) }

    /// Fades out, then stops the engine so it costs nothing while silent.
    func stop() {
        guard isRunning else { return }
        synth.setTarget(.silent, master: 0)
        isRunning = false
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            if !self.isRunning { self.engine.pause() }
        }
    }
}

/// The DSP. Runs on the audio thread; parameters are plain floats written from the main
/// thread. A torn read only means one sample on the old target, which the smoothing hides.
nonisolated final class NoiseSynth: @unchecked Sendable {
    var sampleRate: Float = 48_000
    private var target = Ambience.Mix.silent
    private var current = Ambience.Mix.silent
    private var master: Float = 0
    private var masterNow: Float = 0

    // Filter and generator state
    private var seed: UInt32 = 0x1234_5678
    private var brown: Float = 0
    private var brown2: Float = 0
    private var pinkB0: Float = 0, pinkB1: Float = 0, pinkB2: Float = 0
    private var windLP: Float = 0
    private var windPhase: Float = 0
    private var rainHP: Float = 0, rainPrev: Float = 0
    private var dropEnv: Float = 0, dropPan: Float = 0.5
    private var crackleEnv: Float = 0
    private var dronePhase1: Float = 0, dronePhase2: Float = 0

    func setTarget(_ mix: Ambience.Mix, master: Float) {
        target = mix
        self.master = master
    }

    func setMaster(_ value: Float) { master = value }

    /// The render block runs on the real-time audio thread, so it must be made here, outside
    /// the main actor: a closure written in main-actor code is checked for the main thread when
    /// called, and that check traps on the audio thread.
    func makeSourceNode(format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { [self] _, _, frames, buffers in
            render(frames: Int(frames), buffers: UnsafeMutableAudioBufferListPointer(buffers))
            return noErr
        }
    }

    private func noise() -> Float {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return Float(seed >> 8) / Float(1 << 24) * 2 - 1
    }

    func render(frames: Int, buffers: UnsafeMutableAudioBufferListPointer) {
        guard buffers.count >= 1,
              let leftData = buffers[0].mData,
              let rightData = (buffers.count > 1 ? buffers[1] : buffers[0]).mData else { return }
        let left = leftData.assumingMemoryBound(to: Float.self)
        let right = rightData.assumingMemoryBound(to: Float.self)
        // ~4 s crossfade between moods, ~1 s on volume.
        let mixStep = 1 / (sampleRate * 4)
        let masterStep = 1 / (sampleRate * 1)
        let twoPi = Float.pi * 2

        for i in 0..<frames {
            current.room += (target.room - current.room) * mixStep * 4
            current.wind += (target.wind - current.wind) * mixStep * 4
            current.rain += (target.rain - current.rain) * mixStep * 4
            current.fire += (target.fire - current.fire) * mixStep * 4
            current.drone += (target.drone - current.drone) * mixStep * 4
            masterNow += (master - masterNow) * masterStep * 4

            let white = noise()

            // Room tone: soft pink noise.
            pinkB0 = 0.99765 * pinkB0 + white * 0.0990460
            pinkB1 = 0.96300 * pinkB1 + white * 0.2965164
            pinkB2 = 0.57000 * pinkB2 + white * 1.0526913
            let pink = (pinkB0 + pinkB1 + pinkB2 + white * 0.1848) * 0.05
            let room = pink * 0.35

            // Wind: brown noise through a low-pass that opens and closes over ~11 s.
            brown = (brown + white * 0.02) * 0.997
            windPhase += twoPi / (sampleRate * 11)
            if windPhase > twoPi { windPhase -= twoPi }
            let gust = 0.55 + 0.45 * sin(windPhase) * sin(windPhase * 0.37 + 1)
            let cutoff = 0.004 + 0.02 * gust
            windLP += (brown - windLP) * cutoff
            // Brown noise peaks near 1 after the filter; 3 keeps a full-strength wind below clipping.
            let wind = windLP * 3 * gust

            // Rain: high-passed white noise as hiss, plus scattered drops.
            rainHP = 0.7 * (rainHP + white - rainPrev)
            rainPrev = white
            if dropEnv < 0.001, noise() > 0.9993 { dropEnv = 1; dropPan = (noise() + 1) / 2 }
            dropEnv *= 0.9965
            let drop = white * dropEnv * 0.35
            let rainBed = rainHP * 0.09

            // Fire: a low rumble with crackles.
            brown2 = (brown2 + white * 0.03) * 0.995
            if crackleEnv < 0.01, noise() > 0.9996 { crackleEnv = 0.4 + (noise() + 1) * 0.3 }
            crackleEnv *= 0.993
            let fire = brown2 * 0.5 + rainHP * crackleEnv * 0.5

            // Drone: two low sines a fraction of a hertz apart, so it slowly beats.
            dronePhase1 += twoPi * 55 / sampleRate
            dronePhase2 += twoPi * 55.6 / sampleRate
            if dronePhase1 > twoPi { dronePhase1 -= twoPi }
            if dronePhase2 > twoPi { dronePhase2 -= twoPi }
            let drone = (sin(dronePhase1) + sin(dronePhase2) * 0.8) * 0.05

            let bed = room * current.room + wind * current.wind + rainBed * current.rain + fire * current.fire + drone * current.drone
            let gain = masterNow * 0.8
            let dropL = drop * current.rain * (1 - dropPan)
            let dropR = drop * current.rain * dropPan
            // A soft limiter (tanh): quiet sound passes untouched, a loud peak bends instead of
            // clipping into a crackle.
            left[i] = tanh((bed + dropL) * gain)
            right[i] = tanh((bed * 0.96 + dropR) * gain)
        }
    }
}
