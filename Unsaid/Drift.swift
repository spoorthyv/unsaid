import Foundation

/// A slow, wandering path for one of the glows at the top, so the color is never quite still.
/// Each axis mixes two waves whose lengths don't line up, so it heads every which way and doesn't visibly repeat.
struct Drift {
    /// Seconds for each wave to come around: two sideways, two up and down.
    var x: (Double, Double)
    var y: (Double, Double)
    /// Where along its path it starts.
    var phase: Double

    /// Different lengths for each side, so the two colors move on their own.
    static let left = Drift(x: (13, 7.9), y: (10.3, 6.7), phase: 0.6)
    static let right = Drift(x: (11.2, 8.7), y: (14.1, 7.3), phase: 3.9)

    /// How far off center it is at this moment, from -1 to 1 each way.
    func offset(at time: Double) -> CGSize {
        func wave(_ period: Double, _ shift: Double) -> Double { sin(time / period * 2 * .pi + phase + shift) }
        return CGSize(width: 0.68 * wave(x.0, 0) + 0.32 * wave(x.1, 2.1),
                      height: 0.68 * wave(y.0, 1.4) + 0.32 * wave(y.1, 4.4))
    }
}
