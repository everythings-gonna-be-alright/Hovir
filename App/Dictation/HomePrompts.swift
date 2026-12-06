import Foundation

/// The main screen's big line, an invitation to speak that changes at each opening, as a friend would ask: "Talk to
/// me.", "What's on your mind?", in the evening "How was your day?". Someone new is told plainly what to do ("Say
/// something.") until there's something in History. None of them says the app is listening: the mic is off until
/// it's pressed. Each is a key in the catalog (every language).
enum HomePrompts {
    /// the plain instruction: someone new, and App Store screenshots
    static let plain = "Say something."

    /// any time of day
    static let general = [
        plain,
        "Talk to me.",
        "What's on your mind?",
        "Think out loud.",
        "Speak, I'll type.",
        "Ready when you are.",
        "Tell me everything.",
        "Say it, don't type it.",
    ]

    /// the time of day's own two
    static func own(_ part: DayPart) -> [String] {
        switch part {
        case .morning: ["What's the plan today?", "Morning thoughts?"]
        case .day: ["What's next?", "Got an idea?"]
        case .evening: ["How was your day?", "Anything to remember?"]
        case .night: ["Late-night thoughts?", "Tell me before you forget."]
        }
    }

    /// Every prompt of that time of day, in their turn: its own two among the rest. The general ones keep their
    /// places in every part of the day, so two openings in a row never say the same, even across a change of part.
    static func pool(_ part: DayPart) -> [String] {
        let o = own(part)
        var p: [String] = [o[0]]
        p.append(contentsOf: general[0..<4])
        p.append(o[1])
        p.append(contentsOf: general[4...])
        return p
    }

    /// This opening's prompt (the catalog's key): the turn counts the app's openings (kept across launches).
    static func pick(turn: Int, dayPart: DayPart, hasHistory: Bool) -> String {
        guard hasHistory else { return plain }
        let p = pool(dayPart)
        return p[((turn % p.count) + p.count) % p.count]
    }
}
