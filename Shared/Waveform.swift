import SwiftUI

/// Rolling mic-level bars, newest on the right. Fed ~12 levels a second; the bars spring to each
/// new height so the motion reads as voice, not as a jittery meter.
struct LiveWaveform: View {
    var levels: [Float]
    var bars = 28
    var tint: Color = .live

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let spacing: CGFloat = 3
            let width = max(2, (geo.size.width - spacing * CGFloat(bars - 1)) / CGFloat(bars))
            HStack(alignment: .center, spacing: spacing) {
                ForEach(0..<bars, id: \.self) { i in
                    let level = value(at: i)
                    Capsule()
                        .fill(tint.opacity(0.35 + 0.65 * Double(i) / Double(bars)))
                        .frame(width: width, height: max(width, geo.size.height * CGFloat(level)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion ? nil : .spring(response: 0.18, dampingFraction: 0.7), value: levels)
        }
        .accessibilityHidden(true)
    }

    /// Right-aligned: the last `bars` levels, padded with silence on the left.
    private func value(at i: Int) -> Float {
        let offset = bars - levels.count
        guard i >= offset else { return 0.06 }
        return max(0.06, min(1, levels[i - offset]))
    }
}

/// The background glow behind the main screen and onboarding. Styles under trial (Settings › Background, DEBUG):
/// each drifts by itself and swells with the voice (`level`, 0...1).
enum AuraStyle: String, CaseIterable, Identifiable {
    case classic, brandGlow, aurora, waveLight, liquid
    var id: String { rawValue }
    var name: String {
        switch self {
        case .classic: "Classic"
        case .brandGlow: "Brand Glow"
        case .aurora: "Aurora"
        case .waveLight: "Wave Light"
        case .liquid: "Liquid"
        }
    }
    static let key = "auraStyle"
    static var current: AuraStyle {
        #if DEBUG
        if let s = ProcessInfo.processInfo.environment["HOVIR_AURA"].flatMap(AuraStyle.init) { return s }
        #endif
        return UserDefaults.standard.string(forKey: key).flatMap(AuraStyle.init) ?? .classic
    }
}

struct Aura: View {
    var active: Bool
    var level: Float = 0
    var listeningTint: Color = .live

    @AppStorage(AuraStyle.key) private var styleRaw = AuraStyle.classic.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme

    private var style: AuraStyle {
        #if DEBUG
        if let s = ProcessInfo.processInfo.environment["HOVIR_AURA"].flatMap(AuraStyle.init) { return s }
        #endif
        return AuraStyle(rawValue: styleRaw) ?? .classic
    }

    /// DEBUG: HOVIR_AURA_LIVE fakes a speaking voice (simulator screenshots of the listening glow)
    private var fakeLive: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["HOVIR_AURA_LIVE"] != nil
        #else
        false
        #endif
    }

    var body: some View {
        // the new styles move all the time (gently at rest); classic only while active
        let moving = (style == .classic ? active : true) && !reduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving)) { context in
            let t = Float(context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600))
            let on = active || fakeLive
            let lv = fakeLive ? 0.45 + 0.35 * sin(t * 5) * sin(t * 1.7) : (active ? min(level, 1) : 0)
            switch style {
            case .classic:
                MeshGradient(width: 3, height: 3, points: classicPoints(t), colors: classicColors(on))
                    .blur(radius: 50)
                    .opacity(classicOpacity(on, lv))
            case .brandGlow: BrandGlow(t: t, active: on, level: lv, dark: scheme == .dark)
            case .aurora: AuroraRibbons(t: t, active: on, level: lv, dark: scheme == .dark)
            case .waveLight: WaveLight(t: t, active: on, level: lv, dark: scheme == .dark)
            case .liquid: LiquidBlobs(t: t, active: on, level: lv, dark: scheme == .dark)
            }
        }
        .opacity(reduceTransparency && style != .classic ? 0.5 : 1)
        .animation(.smooth(duration: 0.8), value: active)
        .animation(.smooth(duration: 0.2), value: level)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: classic (the original: brand, yellow and the red "live" tint)

    private func classicOpacity(_ on: Bool, _ lv: Float) -> Double {
        let base = scheme == .dark ? 0.55 : 0.45
        let idle = reduceTransparency ? 0.08 : 0.16
        return on ? base + Double(lv) * 0.4 : idle
    }

    private func classicColors(_ on: Bool) -> [Color] {
        let accent: Color = on ? listeningTint : .brand
        return [.brand, .accent, accent,
                .accent, accent.opacity(0.8), .brand,
                .clear, .clear, .clear]
    }

    private func classicPoints(_ t: Float) -> [SIMD2<Float>] {
        let w: Float = reduceMotion ? 0 : 0.12
        func d(_ phase: Float) -> Float { sin(t * 0.7 + phase) * w }
        return [
            SIMD2(0, 0), SIMD2(0.5 + d(0), 0), SIMD2(1, 0),
            SIMD2(0, 0.45 + d(1)), SIMD2(0.5 + d(2), 0.5 + d(3)), SIMD2(1, 0.45 + d(4)),
            SIMD2(0, 1), SIMD2(0.5, 1), SIMD2(1, 1),
        ]
    }
}

// MARK: - trial styles

private extension Color {
    static let navy = Color(red: 0.02, green: 0.12, blue: 0.38)
    static let azure = Color(red: 0.16, green: 0.52, blue: 1.0)
    static let sky = Color(red: 0.35, green: 0.78, blue: 1.0)
    static let sun = Color(red: 1.0, green: 0.84, blue: 0.0)
}

/// Brand Glow: a deep blue field with one yellow light that drifts across it and never mixes into brown
/// (it sits on its own blurred layer). The voice brightens the blue and grows the light.
private struct BrandGlow: View {
    let t: Float, active: Bool, level: Float, dark: Bool

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let k = CGFloat(level)
            ZStack {
                MeshGradient(width: 3, height: 3, points: [
                    [0, 0], [0.5 + 0.1 * sin(t * 0.5), 0], [1, 0],
                    [0, 0.5 + 0.08 * sin(t * 0.6 + 1)], [0.5 + 0.12 * sin(t * 0.4 + 2), 0.45 + 0.1 * cos(t * 0.5)], [1, 0.5 + 0.08 * cos(t * 0.7)],
                    [0, 1], [0.5, 1], [1, 1],
                ], colors: [
                    .navy, .azure, .navy,
                    .azure.opacity(0.9), .sky, .azure.opacity(0.9),
                    .clear, .clear, .clear,
                ])
                .opacity(dark ? 0.75 : 0.5)
                Circle()
                    .fill(Color.sun)
                    .frame(width: w * (0.22 + 0.16 * k), height: w * (0.22 + 0.16 * k))
                    .position(x: w * (0.5 + 0.3 * CGFloat(sin(t * 0.35))), y: h * (0.14 + 0.06 * CGFloat(cos(t * 0.5))))
                    .blur(radius: 40)
                    .opacity((dark ? 0.5 : 0.6) + 0.3 * Double(k))
            }
            .blur(radius: 24)
            .opacity(active ? 1 : 0.55)
            .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
        }
    }
}

/// Aurora: three soft ribbons of light flowing sideways, blue, sky and a thin yellow one. Speaking makes
/// them wave higher and glow brighter.
private struct AuroraRibbons: View {
    let t: Float, active: Bool, level: Float, dark: Bool

    var body: some View {
        Canvas { ctx, size in
            let k = Double(level)
            let ribbons: [(Color, Double, Double, Double, Double)] = [
                // colour, centre (0...1 of height), thickness, speed, phase
                (.azure, 0.26, 0.20, 0.45, 0),
                (.sky, 0.34, 0.10, 0.6, 2),
                (.sun, 0.10, 0.05, 0.8, 4),
            ]
            ctx.addFilter(.blur(radius: 16))
            for (color, centre, thickness, speed, phase) in ribbons {
                var path = Path()
                let amp = size.height * (0.05 + 0.10 * k)
                let steps = 40
                var top: [CGPoint] = [], bottom: [CGPoint] = []
                for i in 0...steps {
                    let x = size.width * Double(i) / Double(steps)
                    let u = Double(i) / Double(steps) * .pi * 2
                    let y = size.height * centre + amp * sin(u * 1.2 + Double(t) * speed + phase)
                    let th = size.height * thickness * (0.6 + 0.4 * sin(u + Double(t) * speed * 0.7 + phase))
                    top.append(CGPoint(x: x, y: y - th / 2))
                    bottom.append(CGPoint(x: x, y: y + th / 2))
                }
                path.addLines(top)
                path.addLines(bottom.reversed())
                path.closeSubpath()
                ctx.fill(path, with: .color(color.opacity((dark ? 0.55 : 0.45) + 0.35 * k)))
            }
        }
        .opacity(active ? 1 : 0.6)
        .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
    }
}

/// Wave Light: the logo's bars as soft columns of light, blue at the edges and yellow in the middle,
/// breathing at rest and dancing with the voice.
private struct WaveLight: View {
    let t: Float, active: Bool, level: Float, dark: Bool

    var body: some View {
        Canvas { ctx, size in
            let n = 9
            let gap = size.width / CGFloat(n + 1)
            let barW = gap * 0.42
            ctx.addFilter(.blur(radius: 9))
            for i in 0..<n {
                let x = gap * CGFloat(i + 1)
                let fromCentre = abs(Double(i) - Double(n - 1) / 2) / (Double(n - 1) / 2)  // 0 middle ... 1 edges
                let breathe = 0.5 + 0.5 * sin(Double(t) * 1.1 + Double(i) * 0.7)
                let voice = Double(level) * (0.6 + 0.4 * sin(Double(t) * 6 + Double(i) * 1.3))
                let hFrac = 0.16 + 0.1 * breathe + 0.3 * voice
                let h = size.height * hFrac * (1 - 0.35 * fromCentre)
                let rect = CGRect(x: x - barW / 2, y: size.height * 0.24 - h / 2, width: barW, height: h)
                let color: Color = fromCentre < 0.3 ? .sun : fromCentre < 0.7 ? .sky : .azure
                ctx.fill(Path(roundedRect: rect, cornerRadius: barW / 2),
                         with: .color(color.opacity((dark ? 0.6 : 0.5) + 0.3 * Double(level))))
            }
        }
        .opacity(active ? 1 : 0.55)
        .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
    }
}

/// Liquid: blue drops that drift, merge and split like liquid (a blur + alpha threshold "goo"), lit with a
/// blue-to-yellow gradient and a soft glow; the voice swells the drops.
private struct LiquidBlobs: View {
    let t: Float, active: Bool, level: Float, dark: Bool

    var body: some View {
        let goo = Canvas { ctx, size in
            ctx.addFilter(.alphaThreshold(min: 0.5, color: .white))
            ctx.addFilter(.blur(radius: 18))
            ctx.drawLayer { layer in
                let k = CGFloat(level)
                let drops: [(CGFloat, CGFloat, CGFloat, Float, Float)] = [
                    // x, y (0...1), radius (of width), speed, phase
                    (0.28, 0.12, 0.13, 0.35, 0), (0.70, 0.10, 0.12, 0.42, 1.5),
                    (0.50, 0.20, 0.09, 0.55, 3), (0.14, 0.24, 0.06, 0.6, 4.2),
                    (0.86, 0.22, 0.07, 0.5, 5.1),
                ]
                for (x, y, r, speed, phase) in drops {
                    let rr = size.width * r * (1 + 0.35 * k)
                    let cx = size.width * (x + 0.12 * CGFloat(sin(t * speed + phase)))
                    let cy = size.height * (y + 0.07 * CGFloat(cos(t * speed * 1.3 + phase)))
                    layer.fill(Path(ellipseIn: CGRect(x: cx - rr, y: cy - rr, width: rr * 2, height: rr * 2)), with: .color(.white))
                }
            }
        }
        ZStack {
            // soft halo
            LinearGradient(colors: [.azure, .sky, .sun], startPoint: .topLeading, endPoint: .bottomTrailing)
                .mask(goo).blur(radius: 36).opacity(dark ? 0.55 : 0.4)
            // the liquid itself
            LinearGradient(colors: [.azure, .sky, .sun.opacity(0.9)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .mask(goo).blur(radius: 3).opacity(dark ? 0.35 : 0.3)
        }
        .opacity(active ? 1 : 0.6)
        .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
    }
}
