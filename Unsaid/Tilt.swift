import CoreMotion
import Foundation

/// How far the phone is leaning right now, for the glow at the top. Nothing is stored or sent.
final class Tilt {
    private let motion = CMMotionManager()
    private var filter = TiltFilter()
    private var last: Date?

    func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        filter = TiltFilter()
        last = nil
        motion.deviceMotionUpdateInterval = 1 / 30
        motion.startDeviceMotionUpdates()
    }

    func stop() { motion.stopDeviceMotionUpdates() }

    /// The lean at this frame, from -1 to 1 each way: x is right, y is toward upright. Zero without a sensor.
    func sample(at now: Date) -> CGSize {
        guard let g = motion.deviceMotion?.gravity else { return .zero }
        let dt = last.map { now.timeIntervalSince($0) } ?? 0
        last = now
        return filter.step(x: g.x, y: g.z, dt: dt)
    }
}

/// Turns the direction of gravity into a lean, smoothing out shaky hands. The same angle always gives
/// the same lean, so the glow only moves when the phone does.
struct TiltFilter {
    /// How a phone is usually held: level side to side, tipped back a bit.
    private static let usual = SIMD2(0, -0.6)
    /// Starts at the usual hold, so the glow eases into place when the app opens.
    private var smooth = TiltFilter.usual

    mutating func step(x: Double, y: Double, dt: Double) -> CGSize {
        let dt = min(max(dt, 0), 0.1)
        smooth += (SIMD2(x, y) - smooth) * (1 - exp(-dt / 0.18))
        // Leans of about 30° get most of the way; past that it eases off instead of running away.
        let d = (smooth - Self.usual) * 2
        return CGSize(width: tanh(d.x), height: tanh(d.y))
    }
}
