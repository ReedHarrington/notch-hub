import AppKit
import NotchCore
import SwiftUI

/// The cat, with the mood that fits the moment.
struct Pet: View {
    let hub: Hub
    let isStill: Bool
    var isHappy = false

    var body: some View {
        // Bedtime comes without anything else changing.
        TimelineView(.everyMinute) { moment in
            let mood = PetMood.now(hour: Calendar.current.component(.hour, from: moment.date), isMusicPlaying: hub.player.track?.isPlaying == true, battery: hub.battery.percent, isPluggedIn: hub.battery.isPluggedIn)
            Cat(mood: mood, isHappy: isHappy, isStill: isStill).frame(width: CatView.size.width, height: CatView.size.height).help(mood.words)
                .accessibilityElement().accessibilityLabel(mood.words)
        }
    }
}

/// The cat on Home. A click pets it.
struct PetButton: View {
    let hub: Hub
    @Environment(\.accessibilityReduceMotion) private var isStill
    @ViewState private var pets = 0

    var body: some View {
        Button { pets += 1 } label: {
            Pet(hub: hub, isStill: isStill, isHappy: pets > 0)
                .offset(y: pets > 0 && !isStill ? -2 : 0)
                .overlay(alignment: .topTrailing) {
                    if pets > 0 { Image(systemName: "heart.fill").font(.system(size: 8)).foregroundStyle(WellnessView.red).offset(x: 5, y: -3).transition(.scale.combined(with: .opacity)) }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain).fixedSize().accessibilityLabel("Pet your cat")
        .animation(isStill ? nil : .spring(duration: 0.3, bounce: 0.5), value: pets > 0)
        .task(id: pets) {
            guard pets > 0 else { return }
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { pets = 0 }
        }
    }
}

private struct Cat: NSViewRepresentable {
    let mood: PetMood, isHappy: Bool, isStill: Bool
    func makeNSView(context: Context) -> CatView { CatView() }
    func updateNSView(_ view: CatView, context: Context) { view.show(mood, isHappy: isHappy, isStill: isStill) }
}

/// Pixel art, as in an old video game. It changes only when it blinks or steps, so between those it costs nothing.
final class CatView: NSView {
    private static let pixel: CGFloat = 1.5 // whole dots on a Retina screen
    static let size = CGSize(width: 16 * pixel, height: 13 * pixel)
    private var mood: PetMood?, isHappy = false, isStill = false
    private var timer: Timer?
    private var beat = 0

    init() {
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        wantsLayer = true
        layer?.magnificationFilter = .nearest
        layer?.minificationFilter = .nearest
    }
    required init?(coder: NSCoder) { nil }
    override var intrinsicContentSize: NSSize { Self.size }

    func show(_ mood: PetMood, isHappy: Bool, isStill: Bool) {
        guard mood != self.mood || isHappy != self.isHappy || isStill != self.isStill else { return }
        (self.mood, self.isHappy, self.isStill) = (mood, isHappy, isStill)
        start()
    }

    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); start() }

    private func start() {
        timer?.invalidate(); timer = nil
        draw()
        guard window != nil, !isStill, !isHappy else { return }
        switch mood {
        case .dancing: every(0.4) { $0.beat += 1; $0.draw(step: $0.beat % 2) }
        case .awake: every(4) { cat in
            cat.draw(isShut: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak cat] in if cat?.mood == .awake { cat?.draw() } }
        }
        default: break
        }
    }

    private func every(_ seconds: Double, _ step: @escaping @MainActor (CatView) -> Void) {
        let timer = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in MainActor.assumeIsolated { if let self { step(self) } } }
        timer.tolerance = seconds / 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func draw(isShut: Bool = false, step: Int = 0) {
        var rows = Self.cat.map(Array.init)
        if isShut || isHappy || mood == .asleep || mood == .tired { rows[4][1] = "D"; rows[4][5] = "D" }
        if mood == .tired { Self.put(Self.lowTail, into: &rows) }
        if mood == .asleep, !isHappy { Self.put(Self.snore, into: &rows) }
        if step == 1 {
            // The other feet are up, and the tail swings.
            for x in [2, 3, 9, 10] { rows[12][x] = "."; rows[11][x] = "W" }
            Self.put(Self.swungTail, into: &rows)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contents = Self.image(rows)
        CATransaction.commit()
    }

    private static let cat = [
        ".O...O..........",
        ".OO.OO.......OO.",
        ".OOOOO........OO",
        "OODODOO.......OO",
        "OKOOOKO......OO.",
        "OOOPOOO.....OO..",
        "OWWWWWOOOOOOOO..",
        ".OWWWODOODOOOO..",
        "..OOOODOODOODO..",
        "..OOOODOODOODO..",
        "..OOWWWWWWWOOO..",
        "..OO.OO..OO.OO..",
        "..WW.WW..WW.WW..",
    ]
    /// Each covers the right side from its first row on. A space keeps what is there.
    private static let swungTail = (row: 1, lines: ["............OO..", "...........OO...", "...........OO...", "............OO..", "............OO.."])
    private static let lowTail = (row: 1, lines: ["................", "................", "................", "................", "................", "              O ", "              OO", "               O", "               O"])
    private static let snore = (row: 0, lines: ["        ZZZZ", "          Z", "         Z", "        ZZZZ"])

    private static func put(_ part: (row: Int, lines: [String]), into rows: inout [[Character]]) {
        for (y, line) in part.lines.enumerated() {
            for (x, dot) in line.enumerated() where dot != " " && x > 6 { rows[part.row + y][x] = dot }
        }
    }

    private static func image(_ rows: [[Character]]) -> CGImage? {
        let colors: [Character: UInt32] = ["O": 0xF79B3BFF, "D": 0xB85C1AFF, "W": 0xFFF1DCFF, "K": 0x1A1016FF, "P": 0xFF7FA0FF, "Z": 0x9FB4FFFF]
        let dots = rows.joined().map { (colors[$0] ?? 0).bigEndian }
        guard let data = CGDataProvider(data: dots.withUnsafeBytes { Data($0) } as CFData) else { return nil }
        return CGImage(width: rows[0].count, height: rows.count, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rows[0].count * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
