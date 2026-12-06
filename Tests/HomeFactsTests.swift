import Foundation
import Testing
@testable import Hovir

/// The main screen's line over "Say something.": now and then a fact from the user's own History in place of the
/// greeting. Counted on the iPhone from History; nothing leaves it.
struct HomeFactsTests {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2  // Monday
        return c
    }()
    /// Saturday 5 December 2026, 19:00
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 19))! }
    private func daysAgo(_ n: Int, hour: Int = 10) -> Date {
        calendar.date(byAdding: .day, value: -n, to: calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now)!)!
    }
    private func words(_ n: Int) -> String { Array(repeating: "word", count: n).joined(separator: " ") }

    private func item(_ text: String, _ date: Date, source: Dictation.Source = .app, duration: TimeInterval = 0,
                      session: UUID? = nil) -> Dictation {
        Dictation(text: text, date: date, lang: "en", duration: duration, session: session, source: source)
    }

    @Test func countsWordsTodayAndThisWeek() {
        let items = [item(words(30), daysAgo(0)), item(words(50), daysAgo(2)), item(words(500), daysAgo(9))]
        let facts = HomeFacts.facts(items, now: now, calendar: calendar)
        #expect(facts.contains(.wordsToday(30)))
        #expect(facts.contains(.wordsWeek(80)))  // Monday on: not the one nine days ago
    }

    @Test func articlesAreNotTheUsersWords() {
        let items = [item(words(40), daysAgo(0)), item(words(3000), daysAgo(0), source: .web)]
        let facts = HomeFacts.facts(items, now: now, calendar: calendar)
        #expect(facts.contains(.wordsToday(40)))
        #expect(facts.contains(.articlesWeek(1)))
    }

    @Test func countsKeyboardMessagesAndTranslatedPhrases() {
        let s = UUID()
        let items = [item("hi there", daysAgo(0), source: .keyboard), item("on my way", daysAgo(1), source: .keyboard),
                     item("Привіт", daysAgo(1), session: s), item("Де вокзал?", daysAgo(1), session: s),
                     item("Дякую", daysAgo(1), session: s)]
        let facts = HomeFacts.facts(items, now: now, calendar: calendar)
        #expect(facts.contains(.keyboardWeek(2)))
        #expect(facts.contains(.phrasesWeek(3)))
    }

    @Test func typingTimeSavedAgainstSpeakingTime() {
        // 720 words spoken in 4 minutes: 20 minutes to type at 36 a minute, 16 saved
        let items = [item(words(720), daysAgo(1), duration: 240)]
        #expect(HomeFacts.facts(items, now: now, calendar: calendar).contains(.minutesSaved(16)))
    }

    @Test func daysInARow() {
        let items = [item("a b c", daysAgo(0)), item("a b c", daysAgo(1)), item("a b c", daysAgo(2)),
                     item("a b c", daysAgo(4))]
        #expect(HomeFacts.facts(items, now: now, calendar: calendar).contains(.streak(3)))
        // nothing yet today: a run up to yesterday still counts
        let upToYesterday = [item("a", daysAgo(1)), item("a", daysAgo(2)), item("a", daysAgo(3))]
        #expect(HomeFacts.facts(upToYesterday, now: now, calendar: calendar).contains(.streak(3)))
    }

    @Test func smallNumbersAreLeftOut() {
        let items = [item("just a few words", daysAgo(0))]
        #expect(HomeFacts.facts(items, now: now, calendar: calendar).isEmpty)
        #expect(HomeFacts.facts([], now: now, calendar: calendar).isEmpty)
    }

    @Test func greetingAndFactsTakeTurns() {
        let facts: [HomeFacts.Fact] = [.wordsToday(30), .articlesWeek(2)]
        #expect(HomeFacts.pick(turn: 0, from: facts) == nil)  // the greeting
        #expect(HomeFacts.pick(turn: 1, from: facts) == .wordsToday(30))
        #expect(HomeFacts.pick(turn: 2, from: facts) == nil)
        #expect(HomeFacts.pick(turn: 3, from: facts) == .articlesWeek(2))
        #expect(HomeFacts.pick(turn: 5, from: facts) == .wordsToday(30))
        #expect(HomeFacts.pick(turn: 1, from: []) == nil)  // nothing to tell: the greeting
    }

    /// in English and Ukrainian, plurals and all (the app's catalog, whatever the simulator's language)
    @Test func factsReadAsSentences() throws {
        let en = try #require(Bundle.main.path(forResource: "en", ofType: "lproj").flatMap(Bundle.init(path:)))
        let uk = try #require(Bundle.main.path(forResource: "uk", ofType: "lproj").flatMap(Bundle.init(path:)))
        let us = Locale(identifier: "en_US"), ua = Locale(identifier: "uk_UA")
        #expect(HomeFacts.Fact.wordsToday(1).text(bundle: en, locale: us) == "1 word dictated today")
        #expect(HomeFacts.Fact.wordsWeek(1200).text(bundle: en, locale: us) == "1,200 words dictated this week")
        #expect(HomeFacts.Fact.wordsToday(21).text(bundle: uk, locale: ua) == "Сьогодні надиктовано 21 слово")
        #expect(HomeFacts.Fact.wordsToday(23).text(bundle: uk, locale: ua) == "Сьогодні надиктовано 23 слова")
        #expect(HomeFacts.Fact.wordsToday(25).text(bundle: uk, locale: ua) == "Сьогодні надиктовано 25 слів")
        #expect(HomeFacts.Fact.streak(5).text(bundle: uk, locale: ua) == "5 днів поспіль із Hovir")
    }
}
