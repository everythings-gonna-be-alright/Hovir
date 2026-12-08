import SwiftUI

/// A tip just went through: a burst from the heart badge, over the card and past its edges. A flash and a ring of
/// light from the badge, then hearts with sakura petals (light) or gold stars (dark) and a few specks thrown up and
/// out, tumbling, slowed by the air and pulled down, fading as they fall; ~2.5 s. Bigger for a bigger tip (a coffee,
/// a cake, a gift). Drawn once per frame in a Canvas while it lasts; not shown at all with Reduce Motion (the card's
/// own crossfade and the haptic are the thanks then).
struct TipCelebration: View {
    /// when it started, and the tip's size (0 coffee, 1 cake, 2 gift)
    let start: Date
    let size: Int
    /// the heart badge's middle, in this view's space
    let origin: CGPoint
    /// dark mode: hearts with gold stars (light: with sakura petals)
    let dark: Bool
    /// thrown as it's made (not in onAppear: once, a burst came out as its rings alone)
    @State private var particles: [Particle]

    static let duration = 3.0

    init(start: Date, size: Int, origin: CGPoint, dark: Bool) {
        self.start = start; self.size = size; self.origin = origin; self.dark = dark
        _particles = State(initialValue: Self.burst(size: size, dark: dark))
    }

    struct Particle {
        enum Kind { case heart, petal, star, speck }
        let kind: Kind
        let vx, vy: Double            // pt/s at the start
        let turn, spin: Double        // degrees, degrees a second
        let size, life: Double        // pt, s
        let tone: Int                 // which of its kind's colours
        let delay: Double             // s after the start
    }

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSince(start)
            Canvas { context, _ in draw(&context, t: t) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// up and out from the badge, most of them upward; more and faster for a bigger tip
    static func burst(size: Int, dark: Bool) -> [Particle] {
        let count = [30, 46, 68][min(max(size, 0), 2)]
        return (0..<count).map { i in
            let r = Double.random(in: 0..<1)
            let kind: Particle.Kind = dark ? (r < 0.34 ? .heart : r < 0.78 ? .star : .speck)
                                           : (r < 0.36 ? .heart : r < 0.78 ? .petal : r < 0.86 ? .star : .speck)
            // mostly up (a fan from left to right), now and then sideways or down
            let angle = Double.random(in: 0..<1) < 0.82 ? Double.random(in: -.pi * 0.93 ... -.pi * 0.07)
                                                         : Double.random(in: -.pi ... .pi)
            let speed = Double.random(in: 150...(360 + 70 * Double(size))) * (kind == .speck ? 1.15 : 1)
            let sizes: ClosedRange<Double> = switch kind {
            case .heart: 8...15
            case .petal: 10...16
            case .star: 5...10
            case .speck: 1.6...3.2
            }
            return Particle(kind: kind, vx: cos(angle) * speed, vy: sin(angle) * speed,
                            turn: .random(in: 0..<360), spin: .random(in: -320...320),
                            size: .random(in: sizes), life: .random(in: 1.6...2.7), tone: .random(in: 0..<3),
                            delay: i < count / 3 ? 0 : .random(in: 0...0.18))   // a third at once, the rest just after
        }
    }

    private func draw(_ context: inout GraphicsContext, t: Double) {
        guard t >= 0, t < Self.duration else { return }
        let pink = SettingsTint.pink, gold = Color.accent
        let glow = dark ? gold : pink
        // the flash at the badge, and a ring of light going out from it (a second, fainter, just after)
        if t < 0.6 {
            let a = 0.5 * (1 - t / 0.6)
            context.fill(Path(ellipseIn: CGRect(x: origin.x - 70, y: origin.y - 70, width: 140, height: 140)),
                         with: .radialGradient(Gradient(colors: [glow.opacity(a), glow.opacity(0)]),
                                               center: origin, startRadius: 0, endRadius: 70))
        }
        for (delay, reach, strength) in [(0.0, 150.0, 0.6), (0.16, 110.0, 0.35)] {
            let u = (t - delay) / 0.95
            guard u > 0, u < 1 else { continue }
            let eased = 1 - pow(1 - u, 3)
            let r = 22 + reach * eased
            context.stroke(Path(ellipseIn: CGRect(x: origin.x - r, y: origin.y - r, width: 2 * r, height: 2 * r)),
                           with: .color(glow.opacity(strength * (1 - u))), lineWidth: 0.6 + 2.4 * (1 - u))
        }
        let heart = context.resolve(Image(systemName: "heart.fill"))
        let hearts: [Color] = [pink, Color(red: 1, green: 0.55, blue: 0.70), dark ? Color(red: 1, green: 0.80, blue: 0.86) : Color(red: 1, green: 0.30, blue: 0.50)]
        let specks: [Color] = [gold, pink, dark ? .white : Color(red: 1, green: 0.80, blue: 0.30)]
        for p in particles {
            let age = t - p.delay
            guard age > 0, age < p.life else { continue }
            // slowed by the air (k), pulled down (g): where it is after `age`
            let k = 1.7, g = 430.0, e = exp(-k * age)
            let x = origin.x + p.vx * (1 - e) / k
            let y = origin.y + p.vy * (1 - e) / k + g * (age / k - (1 - e) / (k * k))
            let alpha = min(1, (p.life - age) / 0.6) * min(1, age / 0.08)
            let pop = min(1, 0.4 + age / 0.15)   // they grow out of the badge
            let s = p.size * pop
            let angle = Angle.degrees(p.turn + p.spin * age)
            var c = context
            c.opacity = alpha
            c.translateBy(x: x, y: y)
            c.rotate(by: angle)
            switch p.kind {
            case .heart:
                var h = heart
                h.shading = .color(hearts[p.tone])
                c.draw(h, in: CGRect(x: -s / 2, y: -s / 2, width: s, height: s * 0.92))
            case .petal:
                c.scaleBy(x: 0.3 + 0.7 * abs(cos(age * 5 + p.turn)), y: 1)   // tumbling
                c.fill(TipShapes.petal(size: s), with: .linearGradient(
                    Gradient(colors: [Color(red: 1, green: 0.42, blue: 0.62), Color(red: 1, green: 0.84, blue: 0.89)]),
                    startPoint: CGPoint(x: 0, y: s / 2), endPoint: CGPoint(x: 0, y: -s / 2)))
            case .star:
                c.fill(TipShapes.star(r: s / 2), with: .radialGradient(
                    Gradient(colors: [.white, Color(red: 1, green: 0.95, blue: 0.70), gold]),
                    center: .zero, startRadius: 0, endRadius: s / 2))
            case .speck:
                c.fill(Path(ellipseIn: CGRect(x: -s / 2, y: -s / 2, width: s, height: s)), with: .color(specks[p.tone]))
            }
        }
    }
}

/// The tip card's hand-drawn shapes: its corner's petals and stars, and the celebration's.
enum TipShapes {
    /// a sakura petal `s` long around (0, 0): narrow at its base (below), two rounded lobes with a notch at its tip
    static func petal(size s: Double) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 0.5 * s))
        p.addCurve(to: CGPoint(x: -0.17 * s, y: -0.47 * s), control1: CGPoint(x: -0.44 * s, y: 0.12 * s), control2: CGPoint(x: -0.40 * s, y: -0.42 * s))
        p.addQuadCurve(to: CGPoint(x: 0, y: -0.34 * s), control: CGPoint(x: -0.06 * s, y: -0.50 * s))
        p.addQuadCurve(to: CGPoint(x: 0.17 * s, y: -0.47 * s), control: CGPoint(x: 0.06 * s, y: -0.50 * s))
        p.addCurve(to: CGPoint(x: 0, y: 0.5 * s), control1: CGPoint(x: 0.40 * s, y: -0.42 * s), control2: CGPoint(x: 0.44 * s, y: 0.12 * s))
        p.closeSubpath()
        return p
    }

    /// a four-pointed star of radius r around (0, 0), its sides drawn in toward the middle
    static func star(r: Double) -> Path {
        var p = Path()
        let c = r * 0.13   // how close to the middle the sides bend: smaller, slimmer points
        p.move(to: CGPoint(x: 0, y: -r))
        p.addQuadCurve(to: CGPoint(x: r, y: 0), control: CGPoint(x: c, y: -c))
        p.addQuadCurve(to: CGPoint(x: 0, y: r), control: CGPoint(x: c, y: c))
        p.addQuadCurve(to: CGPoint(x: -r, y: 0), control: CGPoint(x: -c, y: c))
        p.addQuadCurve(to: CGPoint(x: 0, y: -r), control: CGPoint(x: -c, y: -c))
        p.closeSubpath()
        return p
    }
}
