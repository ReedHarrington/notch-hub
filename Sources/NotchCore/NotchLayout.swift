import CoreGraphics

/// Where things sit around the notch, in screen coordinates (y grows upward).
public struct NotchLayout: Equatable {
    public let notch: CGRect

    public static let openSize = CGSize(width: 620, height: 236)
    /// Widths of the strips beside the closed notch: one for a picture, one for a short text or a level.
    public static let iconWing: CGFloat = 40
    /// For small signs that show often.
    public static let slimWing: CGFloat = 26
    public static let textWing: CGFloat = 58
    /// For a short question.
    public static let nudgeWing: CGFloat = 108
    /// Room around the open panel for its shadow.
    public static let margin: CGFloat = 30

    /// False on a screen without one, where a strip in the middle of the menu bar takes its place.
    public let isReal: Bool

    public init(notch: CGRect, isReal: Bool = true) { self.notch = notch; self.isReal = isReal }

    /// For a screen without a notch.
    public init(plain screen: CGRect, menuBar: CGFloat) {
        let height = max(24, menuBar)
        self.init(notch: CGRect(x: screen.midX - 90, y: screen.maxY - height, width: 180, height: height), isReal: false)
    }

    /// The notch is the gap between the two usable strips at the top of the screen.
    public init?(screen: CGRect, left: CGRect?, right: CGRect?) {
        guard let left, let right, right.minX > left.maxX else { return nil }
        isReal = true
        notch = CGRect(x: left.maxX, y: left.minY, width: right.minX - left.maxX, height: screen.maxY - left.minY)
    }

    public var open: CGRect {
        CGRect(x: notch.midX - Self.openSize.width / 2, y: notch.maxY - Self.openSize.height, width: Self.openSize.width, height: Self.openSize.height)
    }

    public var window: CGRect {
        CGRect(x: open.minX - Self.margin, y: open.minY - Self.margin, width: open.width + Self.margin * 2, height: open.height + Self.margin)
    }

    /// Pointing here opens the panel, strips included. Grown a little because a pointer pushed to the top edge sits on `maxY`.
    /// Without a notch only the very edge does, since menus may be there.
    public func opens(at point: CGPoint, left: CGFloat = 0, right: CGFloat = 0) -> Bool {
        if !isReal { return CGRect(x: notch.minX - left, y: notch.maxY - 2, width: notch.width + left + right, height: 4).contains(point) }
        return CGRect(x: notch.minX - left, y: notch.minY, width: notch.width + left + right, height: notch.height).insetBy(dx: -2, dy: -2).contains(point)
    }

    /// Swipes count beside the closed notch too, so that a song can be skipped without opening it.
    public func takesSwipe(at point: CGPoint, left: CGFloat, right: CGFloat) -> Bool {
        CGRect(x: notch.minX - left - 50, y: notch.minY - 6, width: notch.width + left + right + 100, height: notch.height + 8).contains(point)
    }

    /// The row with the tabs of the open panel.
    public func isOnTabs(_ point: CGPoint) -> Bool { CGRect(x: open.minX, y: notch.minY - 4, width: open.width, height: notch.height + 6).contains(point) }

    /// A dragged file opens it from a little further away.
    public func catchesFile(at point: CGPoint) -> Bool { notch.insetBy(dx: -60, dy: -30).contains(point) }

    /// Leaving this area closes it.
    public func keepsOpen(at point: CGPoint) -> Bool { open.insetBy(dx: -8, dy: -8).contains(point) }
}
