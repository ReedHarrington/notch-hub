// Draws the app icon: swift scripts/make-icon.swift <output.iconset>
import AppKit

let output = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: output, withIntermediateDirectories: true)

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func gradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)!
}

/// Drawn on a 1024 point canvas, with the margins macOS expects.
func draw(_ c: CGContext) {
    let plate = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0, 0.45))
    c.addPath(plate); c.setFillColor(color(0x15181E)); c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(plate); c.clip()
    c.drawLinearGradient(gradient([color(0x39414F), color(0x0D0F13)]), start: CGPoint(x: 300, y: 924), end: CGPoint(x: 700, y: 100),
                         options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.drawRadialGradient(gradient([color(0x5AA9FF, 0.38), color(0x5AA9FF, 0)]), startCenter: CGPoint(x: 512, y: 480), startRadius: 0,
                         endCenter: CGPoint(x: 512, y: 480), endRadius: 420, options: [])
    c.restoreGState()

    // Glass edge, brighter at the top
    c.saveGState()
    c.addPath(plate); c.setLineWidth(10); c.replacePathWithStrokedPath(); c.clip()
    c.drawLinearGradient(gradient([color(0xFFFFFF, 0.55), color(0xFFFFFF, 0.06)]), start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    c.restoreGState()

    // A notch hanging from the top edge, with music bars glowing below it
    c.saveGState()
    c.addPath(plate); c.clip()
    c.addPath(CGPath(roundedRect: CGRect(x: 292, y: 740, width: 440, height: 300), cornerWidth: 64, cornerHeight: 64, transform: nil))
    c.setFillColor(color(0x000000)); c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.setShadow(offset: .zero, blur: 36, color: color(0x5AA9FF, 0.8))
    for (index, height) in [150, 300, 220, 360, 180].enumerated() {
        let bar = CGRect(x: 292 + CGFloat(index) * 95, y: 430 - CGFloat(height) / 2, width: 60, height: CGFloat(height))
        c.addPath(CGPath(roundedRect: bar, cornerWidth: 30, cornerHeight: 30, transform: nil))
    }
    c.setFillColor(color(0x7CBCFF)); c.fillPath()
    c.restoreGState()
}

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        draw(context)
        let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
        try png.write(to: URL(fileURLWithPath: "\(output)/icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
    }
}
