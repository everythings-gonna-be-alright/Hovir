// The tips' App Store images (1024×1024 JPEG, no transparency), in the app's look: its dark page with the main
// screen's blue light rising from the bottom, and one plain white symbol over it, nothing behind it: a coffee for
// the small tip, a cake for the medium, a gift for the large (the tips' own symbols in the app).
//   swift Tools/appstore/tip-images.swift Tools/appstore
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let size: CGFloat = 1024

func image(symbol: String) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    // the page: near black, as the app in dark mode
    ctx.setFillColor(CGColor(srgbRed: 0.02, green: 0.03, blue: 0.06, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
    // the main screen's light: its deep blue wide, its lighter core near the bottom (ButtonLight's restDeep, restCore)
    func glow(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, peak: CGFloat, at y: CGFloat, radius: CGFloat) {
        let stops = (0...16).map { i -> CGFloat in let x = CGFloat(i) / 16; return 1 - x * x * x * (x * (x * 6 - 15) + 10) }
        let colors = stops.map { CGColor(srgbRed: r, green: g, blue: b, alpha: peak * $0) } as CFArray
        let locations = (0...16).map { CGFloat($0) / 16 }
        let gradient = CGGradient(colorsSpace: space, colors: colors, locations: locations)!
        let c = CGPoint(x: size / 2, y: y)
        ctx.drawRadialGradient(gradient, startCenter: c, startRadius: 0, endCenter: c, endRadius: radius, options: [])
    }
    glow(0.05, 0.30, 0.85, peak: 0.95, at: 40, radius: 900)
    glow(0.35, 0.68, 1.0, peak: 0.55, at: 120, radius: 520)
    // the symbol: plain white, centred a little above the middle
    let point: CGFloat = 400
    let config = NSImage.SymbolConfiguration(pointSize: point, weight: .semibold).applying(.init(paletteColors: [.white]))
    let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!.withSymbolConfiguration(config)!
    let s = icon.size, k = 440 / max(s.width, s.height)
    let w = s.width * k, h = s.height * k
    icon.draw(in: NSRect(x: (size - w) / 2, y: (size - h) / 2 + 40, width: w, height: h))
    NSGraphicsContext.restoreGraphicsState()
    // JPEG: fully opaque, no alpha channel (App Store Connect's images take none)
    return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.95])!
}

for (name, symbol) in [("small", "cup.and.saucer.fill"), ("medium", "birthday.cake.fill"), ("large", "gift.fill")] {
    let url = URL(fileURLWithPath: out).appendingPathComponent("tip-\(name).jpg")
    try! image(symbol: symbol).write(to: url)
    print(url.path)
}
