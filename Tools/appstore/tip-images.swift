// The tips' App Store images (1024×1024 JPEG, no transparency): Hovir's icon (blue gradient, yellow wave bars,
// as App/AppIcon.icon) with white hearts under the wave: one for the small tip, two medium, three large.
//   swift Tools/appstore/tip-images.swift Tools/appstore
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let size: CGFloat = 1024

func image(hearts: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    // the icon's fill: top to bottom, srgb(0.05,0.30,0.85) -> srgb(0.20,0.52,0.98)
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                       colors: [CGColor(srgbRed: 0.20, green: 0.52, blue: 0.98, alpha: 1),
                                CGColor(srgbRed: 0.05, green: 0.30, blue: 0.85, alpha: 1)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: size), options: [])
    // the wave (wave.svg's bars, y flipped), smaller and higher to leave room for the hearts
    let bars: [(CGFloat, CGFloat, CGFloat)] = [(229.7, 372.5, 279.0), (397.1, 233.0, 558.0), (564.5, 319.8, 384.4), (731.9, 412.8, 198.4)]
    let scale: CGFloat = 0.62, cx: CGFloat = 512, cy: CGFloat = 610
    let yellow = NSGradient(starting: NSColor(srgbRed: 1, green: 0.894, blue: 0.361, alpha: 1),
                            ending: NSColor(srgbRed: 1, green: 0.784, blue: 0, alpha: 1))!
    for (x, y, h) in bars {
        let w: CGFloat = 99.2
        let r = NSRect(x: cx + (x - 512) * scale, y: cy - (y + h - 512) * scale, width: w * scale, height: h * scale)
        yellow.draw(in: NSBezierPath(roundedRect: r, xRadius: w * scale / 2, yRadius: w * scale / 2), angle: -90)
    }
    // the hearts, white, in a row under the wave
    let heartSize: CGFloat = hearts == 1 ? 190 : hearts == 2 ? 160 : 135
    let gap: CGFloat = 40
    let total = CGFloat(hearts) * heartSize + CGFloat(hearts - 1) * gap
    let config = NSImage.SymbolConfiguration(pointSize: heartSize, weight: .bold)
        .applying(.init(paletteColors: [.white]))
    let heart = NSImage(systemSymbolName: "heart.fill", accessibilityDescription: nil)!.withSymbolConfiguration(config)!
    for i in 0..<hearts {
        let s = heart.size, k = heartSize / max(s.width, s.height)
        let w = s.width * k, h = s.height * k
        let x = (size - total) / 2 + CGFloat(i) * (heartSize + gap) + (heartSize - w) / 2
        heart.draw(in: NSRect(x: x, y: 150 + (heartSize - h) / 2, width: w, height: h))
    }
    NSGraphicsContext.restoreGraphicsState()
    // JPEG: fully opaque, no alpha channel (App Store Connect's images take none)
    return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.95])!
}

for (name, n) in [("small", 1), ("medium", 2), ("large", 3)] {
    let url = URL(fileURLWithPath: out).appendingPathComponent("tip-\(name).jpg")
    try! image(hearts: n).write(to: url)
    print(url.path)
}
