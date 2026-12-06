import Foundation

/// History's date filter: entries from today, the last 7 or 30 days, or between two days picked by hand. Ranges
/// are whole days of the user's calendar: the last 7 days are today and the six before it; a custom range keeps
/// both of its ends whole, whichever way round they were picked.
enum HistoryDateRange: Equatable, Hashable {
    case today, week, month
    case custom(from: Date, to: Date)

    /// the days it covers: from the first day's midnight up to (not including) the midnight after the last
    func interval(now: Date = Date(), calendar: Calendar = .current) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        func days(_ n: Int, from d: Date) -> Date { calendar.date(byAdding: .day, value: n, to: d)! }
        switch self {
        case .today: return DateInterval(start: today, end: days(1, from: today))
        case .week: return DateInterval(start: days(-6, from: today), end: days(1, from: today))
        case .month: return DateInterval(start: days(-29, from: today), end: days(1, from: today))
        case .custom(let a, let b):
            let first = calendar.startOfDay(for: min(a, b)), last = calendar.startOfDay(for: max(a, b))
            return DateInterval(start: first, end: days(1, from: last))
        }
    }

    func contains(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        let i = interval(now: now, calendar: calendar)
        return date >= i.start && date < i.end
    }

    /// what the filter shows while it's on: "Today", "Last 7 Days", "Last 30 Days", or the two days ("Dec 2 – 4")
    func label(now: Date = Date(), calendar: Calendar = .current) -> String {
        switch self {
        case .today: return "Today".localized
        case .week: return "Last 7 Days".localized
        case .month: return "Last 30 Days".localized
        case .custom(let a, let b):
            let first = min(a, b), last = max(a, b)
            if calendar.isDate(first, inSameDayAs: last) { return first.formatted(.dateTime.day().month(.abbreviated)) }
            return (first..<last).formatted(.interval.day().month(.abbreviated))
        }
    }
}
