import SwiftUI

extension View {
    /// Like `onHover`, which stays silent in a panel that never becomes the active window. Works while `Pointer.follow` is called.
    func onPointer(_ action: @escaping (Bool) -> Void) -> some View { background(PointerSensor(action: action)) }
}

/// The panel is never the active window, so while it is open it looks for the pointer itself.
@MainActor
enum Pointer {
    fileprivate static let sensors = NSHashTable<PointerSensor.Sensor>.weakObjects()

    /// Nil means that the panel is closed and nothing is pointed at.
    static func follow(_ point: CGPoint?) { for sensor in sensors.allObjects { sensor.look(at: point) } }
}

private struct PointerSensor: NSViewRepresentable {
    let action: (Bool) -> Void

    func makeNSView(context: Context) -> Sensor { Sensor() }
    func updateNSView(_ view: Sensor, context: Context) { view.action = action }

    final class Sensor: NSView {
        var action: (Bool) -> Void = { _ in }
        private var isInside = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { Pointer.sensors.remove(self) } else { Pointer.sensors.add(self) }
        }

        /// Clicks go to the view in front.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func look(at point: CGPoint?) {
            var isInside = false
            // The visible part only, since a row can be scrolled out of its list. `visibleRect` alone can be larger than the view.
            let area = visibleRect.intersection(bounds)
            if let point, let window, !area.isEmpty { isInside = window.convertToScreen(convert(area, to: nil)).contains(point) }
            guard isInside != self.isInside else { return }
            self.isInside = isInside
            action(isInside)
        }
    }
}
