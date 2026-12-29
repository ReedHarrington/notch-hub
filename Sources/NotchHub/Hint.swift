import SwiftUI

/// The name of the button the pointer rests on. The hints of macOS come and go at random in a panel that is never the active window.
@MainActor
@Observable
final class Hint {
    static let shared = Hint()
    nonisolated static let space = "panel"
    private(set) var text: String?
    private(set) var place = CGRect.zero

    func show(_ text: String, at place: CGRect) { (self.text, self.place) = (text, place) }
    func hide(_ text: String) { if self.text == text { self.text = nil } }
}

private struct Hinted: ViewModifier {
    let text: String, isHovered: Bool
    @ViewState private var place = CGRect.zero

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Hint.space)) } action: { place = $0 }
            .task(id: isHovered ? text : nil) {
                guard isHovered else { return }
                // Only for a pointer that rests.
                try? await Task.sleep(for: .milliseconds(700))
                if !Task.isCancelled { Hint.shared.show(text, at: place) }
            }
            .onChange(of: isHovered) { if !isHovered { Hint.shared.hide(text) } }
            .onChange(of: text) { old, _ in Hint.shared.hide(old) }
            .onDisappear { Hint.shared.hide(text) }
    }
}

extension View {
    func hint(_ text: String, isHovered: Bool) -> some View { modifier(Hinted(text: text, isHovered: isHovered)) }
}

/// Lies over the whole panel and takes no clicks.
struct HintLayer: View {
    var body: some View {
        GeometryReader { area in
            if let text = Hint.shared.text {
                let place = Hint.shared.place, half = min(area.size.width / 2, CGFloat(text.count) * 2.9 + 12)
                Text(text).font(.system(size: 10, weight: .medium)).lineLimit(1).fixedSize()
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Color(white: 0.22), in: .capsule)
                    .position(x: min(max(place.midX, half), area.size.width - half), y: place.maxY + 20 < area.size.height ? place.maxY + 9 : place.minY - 9)
            }
        }
        .allowsHitTesting(false)
    }
}
