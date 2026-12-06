import SwiftUI

/// The part of the day the main screen is opened in: its light's colour and the greeting change with it, so the screen
/// feels a little different morning to night. Always blue, light to deep: the morning a light sky blue, the day
/// Hovir's blue, the evening a deeper blue, the night a dim navy (the owner's rule: blues only, no violet or orange).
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


    /// The light rising from the mic button at rest.
    var light: ButtonLight.Colors {
        switch self {
        case .morning: .init(deep: Color(red: 0.16, green: 0.52, blue: 0.95), core: Color(red: 0.60, green: 0.86, blue: 1.0))
        case .day: ButtonLight.rest
        case .evening: .init(deep: Color(red: 0.03, green: 0.20, blue: 0.70), core: Color(red: 0.26, green: 0.54, blue: 0.98))
        case .night: .init(deep: Color(red: 0.02, green: 0.10, blue: 0.46), core: Color(red: 0.20, green: 0.38, blue: 0.88))
        }
    }

    /// the night's light is dimmer: easier on the eyes in the dark
    var lightStrength: Double { self == .night ? 0.75 : 1 }
}

/// A line that types itself in, letter by letter, once an opening of the app (`since`: when it opened); the rest of
/// the line holds its place, so nothing moves while it types. Timed from the opening, not from the line appearing:
/// shown again later (a tab switch, a dictation ending) it's whole, or carries on where the typing is. At once with
/// Reduce Motion. Lines typed one after another start later (`delay`: the main screen's greeting, then its prompt,
/// then the line under it); a change of text in between (Listening…) shows whole.
struct TypedLine: View {
    let text: String
    let since: Date
    /// from the opening to the first letter: after the light has started to bloom
    var delay = 350
    /// milliseconds a letter
    var pace = 30
    @State private var shown = Int.max
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let chars = Array(text)
        let n = min(shown, chars.count)
        Text("\(Text(String(chars[..<n])))\(Text(String(chars[n...])).foregroundStyle(.clear))")
            .accessibilityLabel(text)
            .task(id: since) {
                let count = chars.count
                guard !reduceMotion else { shown = Int.max; return }
                while true {
                    let elapsed = Int(Date.now.timeIntervalSince(since) * 1000)
                    let n = Self.letters(elapsed: elapsed, delay: delay, pace: pace, count: count)
                    if n >= count { break }
                    shown = n
                    try? await Task.sleep(for: .milliseconds(n == 0 ? max(1, delay - elapsed) : pace))
                    if Task.isCancelled { break }
                }
                shown = Int.max  // whole, whatever the text becomes
            }
    }

    /// how many letters show `elapsed` ms after the opening
    static func letters(elapsed: Int, delay: Int, pace: Int, count: Int) -> Int {
        guard elapsed >= delay else { return 0 }
        return min(count, (elapsed - delay) / max(1, pace))
    }
}
