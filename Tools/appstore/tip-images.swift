// The tips' App Store images (1024×1024 JPEG, no transparency), in the app's current look (only on the store, not
// in the app): the light page of the store screenshots (white into the soft blue at the bottom, a little of the
// main screen's blue light rising), and one Settings-style glyph, large: a white symbol on a bright circle in one of
// Settings' colours, its soft coloured shadow under it. A coffee (amber) for the small tip, a cake (pink) for the
// medium, a gift (violet) for the large.
//   swift Tools/appstore/tip-images.swift Tools/appstore
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let size: CGFloat = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

/// lighter: mixed toward white by `t`
func lift(_ hex: UInt32, _ t: CGFloat) -> CGColor {
    let c = rgb(hex).components!
    return CGColor(srgbRed: c[0] + (1 - c[0]) * t, green: c[1] + (1 - c[1]) * t, blue: c[2] + (1 - c[2]) * t, alpha: 1)
}

func image(symbol: String, tint: UInt32) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    // the page: as the store screenshots (#f7f9fd at the top, through #dfe8f8 to #b9cdf2 at the bottom; y is up)
    let page = CGGradient(colorsSpace: space, colors: [rgb(0xB9CDF2), rgb(0xDFE8F8), rgb(0xF2F5FB), rgb(0xF7F9FD)] as CFArray,
                          locations: [0, 0.28, 0.62, 1])!
    ctx.drawLinearGradient(page, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: size), options: [])
    // the main screen's blue light, soft, rising from the bottom
    func glow(_ color: UInt32, peak: CGFloat, at c: CGPoint, radius: CGFloat) {
        let stops = (0...16).map { i -> CGFloat in let x = CGFloat(i) / 16; return 1 - x * x * x * (x * (x * 6 - 15) + 10) }
        let colors = stops.map { rgb(color, peak * $0) } as CFArray
        let gradient = CGGradient(colorsSpace: space, colors: colors, locations: (0...16).map { CGFloat($0) / 16 })!
        ctx.drawRadialGradient(gradient, startCenter: c, startRadius: 0, endCenter: c, endRadius: radius, options: [])
    }
    glow(0x4A8BFF, peak: 0.30, at: CGPoint(x: size / 2, y: -60), radius: 760)

    // the glyph: a circle in the tip's colour (lighter at the top, as Settings' gradient circles)
    let d: CGFloat = 600
    let circle = CGRect(x: (size - d) / 2, y: (size - d) / 2, width: d, height: d)
    // its soft coloured shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -36), blur: 90, color: rgb(tint, 0.45))
    ctx.setFillColor(rgb(tint))
    ctx.fillEllipse(in: circle)
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addEllipse(in: circle)
    ctx.clip()
    let face = CGGradient(colorsSpace: space, colors: [rgb(tint), lift(tint, 0.28)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(face, start: CGPoint(x: 0, y: circle.minY), end: CGPoint(x: 0, y: circle.maxY), options: [])
    ctx.restoreGState()
    // the symbol: white, centred in the circle
    let config = NSImage.SymbolConfiguration(pointSize: 300, weight: .semibold).applying(.init(paletteColors: [.white]))
    let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!.withSymbolConfiguration(config)!
    let s = icon.size, k = 320 / max(s.width, s.height)
    let w = s.width * k, h = s.height * k
    icon.draw(in: NSRect(x: (size - w) / 2, y: (size - h) / 2, width: w, height: h))
    NSGraphicsContext.restoreGraphicsState()
    // JPEG: fully opaque, no alpha channel (App Store Connect's images take none; the page fills every pixel)
    return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.95])!
}

// Settings' colours (SettingsTint, light): amber, pink, violet
for (name, symbol, tint) in [("tip-small", "cup.and.saucer.fill", UInt32(0xFF7A00)),
                             ("tip-medium", "birthday.cake.fill", UInt32(0xFF1F6E)),
                             ("tip-large", "gift.fill", UInt32(0x8A2BFF))] {
    let url = URL(fileURLWithPath: out).appendingPathComponent("\(name).jpg")
    try! image(symbol: symbol, tint: tint).write(to: url)
    print(url.path)
}
