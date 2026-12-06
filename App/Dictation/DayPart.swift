import SwiftUI

/// The part of the day the main screen is opened in: its light's colour, the fireflies' and the greeting change with
/// it, so the screen feels a little different morning to night. Morning a warm sunrise, the day Hovir's blue, the
/// evening violet, the night a dim indigo.
enum DayPart: String, CaseIterable {
    case morning, day, evening, night

    init(hour: Int) {
        switch hour {
        case 5..<11: self = .morning
        case 11..<17: self = .day
        case 17..<22: self = .evening
        default: self = .night
        }
    }

    /// now (HOVIR_DAYPART=morning|day|evening|night in Debug builds: screenshots of each; App Store screenshots,
    /// HOVIR_SHOTS: always the day's blue, whatever the hour they're taken at)
    static var now: DayPart {
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        if let v = env["HOVIR_DAYPART"], let part = DayPart(rawValue: v) { return part }
        if env["HOVIR_SHOTS"] != nil { return .day }
        #endif
        return DayPart(hour: Calendar.current.component(.hour, from: .now))
    }

    /// the catalog's key
    var greeting: String {
        switch self {
        case .morning: "Good morning"
        case .day: "Good afternoon"
        case .evening: "Good evening"
        case .night: "Good night"
        }
    }

    /// "Good evening · Saturday, 5 December": the greeting for that moment, then the date in the app's language.
    static func greetingLine(_ part: DayPart? = nil, at date: Date = .now, calendar: Calendar = .current,
                             locale: Locale = .current, translate: (String) -> String = { $0.localized }) -> String {
        let part = part ?? DayPart(hour: calendar.component(.hour, from: date))
        let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.wide).day().month(.wide)
        return "\(translate(part.greeting)) · \(date.formatted(style))"
    }

    /// The light rising from the mic button at rest.
    var light: ButtonLight.Colors {
        switch self {
        case .morning: .init(deep: Color(red: 0.93, green: 0.40, blue: 0.22), core: Color(red: 1.0, green: 0.74, blue: 0.48))
        case .day: ButtonLight.rest
        case .evening: .init(deep: Color(red: 0.44, green: 0.20, blue: 0.86), core: Color(red: 0.76, green: 0.56, blue: 1.0))
        case .night: .init(deep: Color(red: 0.12, green: 0.15, blue: 0.56), core: Color(red: 0.42, green: 0.47, blue: 0.96))
        }
    }

    /// the night's light is dimmer: easier on the eyes in the dark
    var lightStrength: Double { self == .night ? 0.75 : 1 }

    /// The fireflies: gold in the morning, sky-white by day, lavender in the evening, starlight at night.
    var firefly: Color {
        switch self {
        case .morning: Color(red: 1.0, green: 0.80, blue: 0.45)
        case .day: Color(red: 0.72, green: 0.88, blue: 1.0)
        case .evening: Color(red: 0.90, green: 0.76, blue: 1.0)
        case .night: Color(red: 0.86, green: 0.90, blue: 1.0)
        }
    }
}

/// One firefly's path, the same each cycle: born at the mic button, it rises slowly and sways, fading in and out so
/// it never pops. All in points, relative to the button's top.
struct Firefly {
    let seed: Int
    /// seconds from birth to fading out
    let life: Double
    /// where in its life it is when the clock reads 0 (so they don't all rise together)
    let offset: Double
    /// sideways from the button's centre at birth
    let spread: Double
    /// sway sideways while rising
    let sway: Double
    /// how high it gets before it's gone
    let height: Double
    /// its glow's radius
    let size: Double
    /// how bright it gets at its brightest
    let peak: Double

    init(seed: Int) {
        self.seed = seed
        var r = Firefly.Random(seed: UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 &+ 1)
        life = 7 + r.next() * 5
        offset = r.next() * 12
        spread = (r.next() - 0.5) * 120
        sway = 6 + r.next() * 12
        height = 200 + r.next() * 200
        size = 1.4 + r.next() * 1.8
        peak = 0.45 + r.next() * 0.45
    }

    struct State { var x: Double; var rise: Double; var opacity: Double }

    /// Where it is `t` seconds into its cycle (any t: it starts over every `life` seconds).
    func state(at t: Double) -> State {
        let local = t.truncatingRemainder(dividingBy: life)
        let p = (local < 0 ? local + life : local) / life
        // eased: quicker off the button, slower near the top
        let rise = height * (1 - (1 - p) * (1 - p))
        let x = spread * (1 + p * 0.5) + sin(p * .pi * 2.6 + Double(seed)) * sway
        // a bell: 0 at birth and death, a soft flicker in between
        let bell = pow(sin(.pi * p), 2)
        let flicker = 0.85 + 0.15 * sin(t * (2.2 + Double(seed % 5) * 0.4) + Double(seed))
        return State(x: x, rise: rise, opacity: bell * peak * flicker)
    }

    /// splitmix64: the same fireflies on every launch
    struct Random {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            return Double(z >> 11) / Double(1 << 53)
        }
    }
}

/// A few tiny lights drifting up from the mic button while the main screen waits: one Canvas at 30 frames a second,
/// a dozen soft dots (no views per dot, no blur). Paused while recording, off with Reduce Motion.
struct Fireflies: View {
    var color: Color
    /// shown and moving (the main screen, not recording)
    var active: Bool
    /// the mic button's centre, from the bottom
    var fromBottom: CGFloat = ButtonLight.orbFromBottom

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    private static let flies = (0..<12).map(Firefly.init(seed:))

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !active)) { context in
                let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
                Canvas { ctx, size in
                    let base = CGPoint(x: size.width / 2, y: size.height - fromBottom - OrbSize.app * 0.35)
                    let dark = scheme == .dark
                    for fly in Self.flies {
                        let s = fly.state(at: t + fly.offset)
                        guard s.opacity > 0.01 else { continue }
                        let c = CGPoint(x: base.x + s.x, y: base.y - s.rise)
                        let r = fly.size * 3.2
                        // the halo, then the bright point in it
                        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                                 with: .radialGradient(Gradient(colors: [color.opacity(s.opacity * (dark ? 0.55 : 0.7)), color.opacity(0)]),
                                                       center: c, startRadius: 0, endRadius: r))
                        let d = fly.size * 0.55
                        ctx.fill(Path(ellipseIn: CGRect(x: c.x - d, y: c.y - d, width: d * 2, height: d * 2)),
                                 with: .color((dark ? Color.white : color).opacity(s.opacity)))
                    }
                }
            }
            .blendMode(scheme == .dark ? .plusLighter : .normal)
            .opacity(active ? 1 : 0)
            .animation(.smooth(duration: 0.6), value: active)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// A line that types itself in, letter by letter, each time `trigger` changes (the app opened); the rest of the
/// line holds its place, so nothing moves while it types. At once with Reduce Motion.
struct TypedLine: View {
    let text: String
    let trigger: Int
    @State private var shown = Int.max
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let chars = Array(text)
        let n = min(shown, chars.count)
        Text("\(Text(String(chars[..<n])))\(Text(String(chars[n...])).foregroundStyle(.clear))")
            .accessibilityLabel(text)
            .task(id: trigger) {
                guard !reduceMotion else { shown = Int.max; return }
                shown = 0
                try? await Task.sleep(for: .milliseconds(350))  // after the light has started to bloom
                for i in 1...max(1, chars.count) {
                    try? await Task.sleep(for: .milliseconds(30))
                    if Task.isCancelled { shown = Int.max; return }
                    shown = i
                }
            }
    }
}
