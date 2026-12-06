import Foundation

/// Now and then, in place of the main screen's greeting, a fact from the user's own History: words dictated today or
/// this week, messages typed by voice, articles listened to, phrases translated, typing time saved, days in a row.
/// Counted on the iPhone from History when the app opens; nothing is sent or kept anywhere else.
enum HomeFacts {
    enum Fact: Equatable {
        case wordsToday(Int), wordsWeek(Int), keyboardWeek(Int), articlesWeek(Int), phrasesWeek(Int)
        case minutesSaved(Int), streak(Int)

        /// the catalog's key (plural variations in each language) and its number
        private var format: (key: String, n: Int) {
            switch self {
            case .wordsToday(let n): ("%lld words dictated today", n)
            case .wordsWeek(let n): ("%lld words dictated this week", n)
            case .keyboardWeek(let n): ("%lld messages typed by voice this week", n)
            case .articlesWeek(let n): ("%lld articles listened to this week", n)
            case .phrasesWeek(let n): ("%lld phrases translated this week", n)
            case .minutesSaved(let n): ("About %lld minutes of typing saved this week", n)
            case .streak(let n): ("%lld days in a row with Hovir", n)
            }
        }

        /// The sentence, in the app's language (or the bundle and locale given: tests).
        func text(bundle: Bundle = .main, locale: Locale = .current) -> String {
            let f = format
            let pattern = bundle.localizedString(forKey: f.key, value: nil, table: nil)
            return String(format: pattern, locale: locale, f.n)
        }
    }

    /// a phone keyboard's typing speed, words a minute (for the time saved)
    static let typingWPM = 36.0

    /// What's worth telling now, most personal first. Small numbers are left out.
    static func facts(_ items: [Dictation], now: Date = .now, calendar: Calendar = .current) -> [Fact] {
        let today = calendar.startOfDay(for: now)
        let week = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? today
        let thisWeek = items.filter { $0.date >= week && $0.date <= now }
        // the user's own words: not articles or transcribed files (someone else's text)
        let spoken = thisWeek.filter { $0.kind != .article && $0.source != .file }
        func words(_ d: Dictation) -> Int { d.text.split(whereSeparator: { $0.isWhitespace }).count }
        let wordsToday = spoken.filter { $0.date >= today }.reduce(0) { $0 + words($1) }
        let wordsWeek = spoken.reduce(0) { $0 + words($1) }

        var out: [Fact] = []
        if wordsToday >= 20 { out.append(.wordsToday(wordsToday)) }
        if wordsWeek >= 50 && wordsWeek > wordsToday { out.append(.wordsWeek(wordsWeek)) }
        let keyboard = thisWeek.filter { $0.kind == .keyboard }.count
        if keyboard >= 2 { out.append(.keyboardWeek(keyboard)) }
        let phrases = thisWeek.filter { $0.kind == .conversation }.count
        if phrases >= 3 { out.append(.phrasesWeek(phrases)) }
        let articles = thisWeek.filter { $0.kind == .article }.count
        if articles >= 1 { out.append(.articlesWeek(articles)) }
        // typing those words against speaking them (only what has a length: dictated, not typed in)
        let timed = spoken.filter { $0.duration > 0 }
        let timedWords = Double(timed.reduce(0) { $0 + words($1) })
        let speaking: TimeInterval = timed.reduce(0) { $0 + $1.duration }
        let saved = Int((timedWords / typingWPM - speaking / 60).rounded(.down))
        if saved >= 5 { out.append(.minutesSaved(saved)) }
        let run = streak(items, today: today, calendar: calendar)
        if run >= 3 { out.append(.streak(run)) }
        return out
    }

    /// Days in a row with something in History, up to today (or up to yesterday, if nothing yet today).
    static func streak(_ items: [Dictation], today: Date, calendar: Calendar) -> Int {
        let days = Set(items.map { calendar.startOfDay(for: $0.date) })
        var day = days.contains(today) ? today : calendar.date(byAdding: .day, value: -1, to: today)!
        var n = 0
        while days.contains(day) {
            n += 1
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return n
    }

    /// Each opening of the app takes the next turn: the greeting, then a fact, the greeting, the next fact… (nil:
    /// the greeting)
    static func pick(turn: Int, from facts: [Fact]) -> Fact? {
        guard turn % 2 == 1, !facts.isEmpty else { return nil }
        return facts[(turn / 2) % facts.count]
    }
}
