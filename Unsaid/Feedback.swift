import AVFoundation
import UIKit

/// Short sine-wave beeps for the countdown, made in memory (no sound files).
final class Sound {
    static let shared = Sound()
    private var players: [AVAudioPlayer] = []

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
    }

    enum Shape { case sine, buzz }

    func beep(_ freq: Double, _ dur: Double, after delay: Double = 0, shape: Shape = .sine) {
        guard let p = try? AVAudioPlayer(data: Self.wav(freq: freq, dur: dur, shape: shape)) else { return }
        players.removeAll { !$0.isPlaying }
        players.append(p)
        p.prepareToPlay()
        p.play(atTime: p.deviceCurrentTime + delay)
    }

    // MARK: Right and wrong (built once and kept loaded, so they play the instant they're called)

    private struct Note { var freq: Double; var dur: Double; var start: Double = 0; var shape: Shape = .sine }
    private var pools: [String: [AVAudioPlayer]] = [:]

    /// Got it: a quick rising two-note chime.
    func correct() { play("correct") }
    /// Busted: a low falling buzz.
    func wrong() { play("wrong") }

    /// Builds the right/wrong sounds ahead of time (call when a turn is about to start).
    func preload() { _ = pool("correct"); _ = pool("wrong") }

    private static let effects: [String: [Note]] = [
        "correct": [Note(freq: 784, dur: 0.12), Note(freq: 1175, dur: 0.22, start: 0.08)],            // G5 → D6
        "wrong": [Note(freq: 233, dur: 0.16, shape: .buzz), Note(freq: 175, dur: 0.30, start: 0.12, shape: .buzz)],
    ]

    private func pool(_ name: String) -> [AVAudioPlayer] {
        if let p = pools[name] { return p }
        let data = Self.wav(Self.effects[name] ?? [])
        // A few copies so quick swipes can overlap.
        let p = (0..<3).compactMap { _ in try? AVAudioPlayer(data: data) }
        p.forEach { $0.prepareToPlay() }
        pools[name] = p
        return p
    }

    private func play(_ name: String) {
        let p = pool(name)
        guard let player = p.first(where: { !$0.isPlaying }) ?? p.first else { return }
        player.currentTime = 0
        player.play()
        player.prepareToPlay()   // stays primed for next time
    }

    private static func wav(freq: Double, dur: Double, shape: Shape) -> Data {
        wav([Note(freq: freq, dur: dur, shape: shape)])
    }

    /// Mixes notes into one 16-bit mono WAV.
    private static func wav(_ notes: [Note]) -> Data {
        let rate = 44_100.0
        let n = Int(rate * (notes.map { $0.start + $0.dur }.max() ?? 0))
        var mix = [Double](repeating: 0, count: n)
        for note in notes {
            let first = Int(rate * note.start), count = Int(rate * note.dur)
            for k in 0..<count where first + k < n {
                let t = Double(k) / rate
                // quick attack, exponential decay (like the web version's gain ramps)
                let gain = t < 0.01 ? 0.25 * t / 0.01 : 0.25 * pow(0.0004, (t - 0.01) / max(0.001, note.dur - 0.01))
                let phase = sin(2 * .pi * note.freq * t)
                // A buzz is a softened square wave: harsher, so it reads as "wrong".
                let wave = note.shape == .sine ? phase : tanh(phase * 3) * 0.6
                mix[first + k] += wave * gain
            }
        }
        let samples = mix.map { Int16(max(-1, min(1, $0)) * Double(Int16.max)) }
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let bytes = UInt32(n * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + bytes)
        d.append(contentsOf: Array("WAVEfmt ".utf8)); u32(16); u16(1); u16(1)
        u32(UInt32(rate)); u32(UInt32(rate) * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(bytes)
        samples.withUnsafeBytes { d.append(contentsOf: $0) }
        return d
    }
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func taboo() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
    static func timeUp() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}
