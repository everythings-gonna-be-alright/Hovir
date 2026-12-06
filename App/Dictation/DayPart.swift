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

/// A line that types itself in, letter by letter, each time `trigger` changes (the app opened); the rest of the
/// line holds its place, so nothing moves while it types. At once with Reduce Motion. Lines typed one after another
/// start later (`delay`: the main screen's greeting, then its prompt, then the line under it); a change of text
/// in between (Listening…) shows whole.
struct TypedLine: View {
    let text: String
    let trigger: Int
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
            .task(id: trigger) {
                guard !reduceMotion else { shown = Int.max; return }
                shown = 0
                try? await Task.sleep(for: .milliseconds(delay))
                for i in 1...max(1, chars.count) {
                    try? await Task.sleep(for: .milliseconds(pace))
                    if Task.isCancelled { shown = Int.max; return }
                    shown = i
                }
                shown = Int.max  // whole, whatever the text becomes
            }
    }
}
