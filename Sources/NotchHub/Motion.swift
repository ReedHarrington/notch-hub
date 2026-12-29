import AppKit
import SwiftUI

/// Moves in a few steps a second. macOS redraws the screen for every step, and that costs far more than the app itself.
/// Rates that are multiples of each other fall on the same moments, so the logo and the bars share their redraws.
@MainActor
private func steps(_ key: String, _ values: [CGFloat], perSecond: Double) -> CAKeyframeAnimation {
    let motion = CAKeyframeAnimation(keyPath: key)
    motion.values = values
    motion.calculationMode = .discrete
    motion.duration = Double(values.count) / perSecond
    motion.beginTime = CACurrentMediaTime().rounded(.down)
    motion.repeatCount = .infinity
    motion.isRemovedOnCompletion = false
    return motion
}

extension Color { static let claude = Color(red: 0.85, green: 0.47, blue: 0.34) }

/// The Claude logo, which turns while Claude works, also moved by Core Animation.
struct Spark: NSViewRepresentable {
    let isMoving: Bool
    func makeNSView(context: Context) -> SparkView { SparkView() }
    func updateNSView(_ view: SparkView, context: Context) { view.isMoving = isMoving }

    final class SparkView: NSView {
        private let shape = CALayer()
        private static let size: CGFloat = 12

        init() {
            super.init(frame: NSRect(x: 0, y: 0, width: Self.size, height: Self.size))
            wantsLayer = true
            shape.frame = bounds
            // Drawn larger than needed, so it stays smooth while it turns.
            shape.contents = ClaudeLogo.tinted(NSColor(Color.claude), size: Self.size).layerContents(forContentsScale: 4)
            shape.contentsScale = 4
            shape.minificationFilter = .trilinear
            layer?.addSublayer(shape)
        }
        required init?(coder: NSCoder) { nil }

        var isMoving = false {
            didSet {
                guard isMoving != oldValue else { return }
                shape.removeAllAnimations()
                guard isMoving else { return }
                // One turn in 16 seconds. Each step moves the tips by less than half a pixel, so it looks smooth.
                shape.add(steps("transform.rotation.z", (0..<192).map { -CGFloat($0) / 192 * 2 * .pi }, perSecond: 12), forKey: "turn")
            }
        }
        override var intrinsicContentSize: NSSize { NSSize(width: Self.size, height: Self.size) }
    }
}
