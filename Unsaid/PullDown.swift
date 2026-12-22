import SwiftUI
import UIKit

/// Reports a finger pulling down anywhere on the view it's behind. Put it in a `.background`.
///
/// A UIKit gesture, because a SwiftUI drag loses to the buttons inside the view: pulling from one would
/// press it. This one only starts for a downward pull, and then cancels the button under the finger.
/// Sideways swipes are left alone, so rows still scroll.
struct PullDown: UIViewRepresentable {
    /// How far down the finger has moved.
    var onPull: (CGFloat) -> Void
    /// The finger lifted, with its final speed in points per second.
    var onRelease: (_ distance: CGFloat, _ speed: CGFloat) -> Void

    func makeUIView(context: Context) -> Catcher { Catcher() }
    func updateUIView(_ v: Catcher, context: Context) {
        v.onPull = onPull
        v.onRelease = onRelease
    }

    final class Catcher: UIView, UIGestureRecognizerDelegate {
        var onPull: (CGFloat) -> Void = { _ in }
        var onRelease: (CGFloat, CGFloat) -> Void = { _, _ in }
        private lazy var pan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(panned))
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            return pan
        }()

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }
        required init?(coder: NSCoder) { fatalError() }

        /// The gesture sits on the page's outermost view, above the buttons; this view only marks the area.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            pan.view?.removeGestureRecognizer(pan)
            guard window != nil else { return }
            var page: UIView = self
            while let up = page.superview, !(up is UIWindow) { page = up }
            page.addGestureRecognizer(pan)
        }

        override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard g === pan else { return true }
            let v = pan.velocity(in: nil)
            return v.y > 0 && v.y > abs(v.x)
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            bounds.contains(touch.location(in: self))
        }

        @objc private func panned() {
            // Measured in the window, because this view moves with the finger.
            let distance = max(0, pan.translation(in: nil).y)
            switch pan.state {
            case .began: pan.setTranslation(.zero, in: nil)
            case .changed: onPull(distance)
            case .ended: onRelease(distance, pan.velocity(in: nil).y)
            case .cancelled, .failed: onRelease(0, 0)
            default: break
            }
        }
    }
}
