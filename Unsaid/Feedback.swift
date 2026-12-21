import AVFoundation
import UIKit

/// Short sine-wave beeps for the countdown, made in memory (no sound files).
final class Sound {
    static let shared = Sound()
    private var players: [AVAudioPlayer] = []

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
    }

    func beep(_ freq: Double, _ dur: Double, after delay: Double = 0) {
        guard let p = try? AVAudioPlayer(data: Self.wav(freq: freq, dur: dur)) else { return }
        players.removeAll { !$0.isPlaying }
        players.append(p)
        p.prepareToPlay()
        p.play(atTime: p.deviceCurrentTime + delay)
    }

    private static func wav(freq: Double, dur: Double) -> Data {
        let rate = 44_100.0
        let n = Int(rate * dur)
        var samples = [Int16](repeating: 0, count: n)
        for i in 0..<n {
            let t = Double(i) / rate
            // quick attack, exponential decay (like the web version's gain ramps)
            let gain = t < 0.01 ? 0.25 * t / 0.01 : 0.25 * pow(0.0004, (t - 0.01) / max(0.001, dur - 0.01))
            samples[i] = Int16(max(-1, min(1, sin(2 * .pi * freq * t) * gain)) * Double(Int16.max))
        }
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
