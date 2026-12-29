import Foundation

/// The way the fingers went.
public enum Swipe: Equatable, Sendable { case left, right, up, down }

/// Turns the small steps of a two-finger scroll into one swipe.
public struct SwipeReader: Equatable, Sendable {
    public static let distance = 45.0
    private var x = 0.0, y = 0.0, isDone = true
    public init() {}

    public mutating func begin() { x = 0; y = 0; isDone = false }
    public mutating func end() { isDone = true }

    /// Right and down are positive. Answers once for each swipe.
    public mutating func move(_ dx: Double, _ dy: Double) -> Swipe? {
        guard !isDone else { return nil }
        x += dx; y += dy
        guard max(abs(x), abs(y)) >= Self.distance else { return nil }
        // Halfway between two ways is neither.
        guard max(abs(x), abs(y)) >= 1.5 * min(abs(x), abs(y)) else { return nil }
        isDone = true
        return abs(x) > abs(y) ? (x < 0 ? .left : .right) : (y < 0 ? .up : .down)
    }
}
