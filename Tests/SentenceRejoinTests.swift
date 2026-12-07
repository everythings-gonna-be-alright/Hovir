import Testing
@testable import Hovir

/// A sentence the recognizer closed at a pause, put back together (Tools/asr-bench/punct.py's `rejoin`, measured
/// there: commas typed as "?" at a 0.7 s pause 7.4% -> 3.7%, no real sentence end joined).
struct SentenceRejoinTests {
    @Test func aSubordinateClauseTakesWhatFollows() {
        #expect(SentenceRejoin.text("Якщо буде час? Я подзвоню.") == "Якщо буде час, я подзвоню.")
        #expect(SentenceRejoin.text("Хоча було холодно. Ми пішли гуляти.") == "Хоча було холодно, ми пішли гуляти.")
        #expect(SentenceRejoin.text("Як тільки прийдеш? Напиши мені.") == "Як тільки прийдеш, напиши мені.")
    }

    @Test func aRelativeOrPurposeClauseJoinsTheOneBefore() {
        #expect(SentenceRejoin.text("Це програма. Яку ми встановили вчора.") == "Це програма, яку ми встановили вчора.")
        #expect(SentenceRejoin.text("Я прийшов раніше. Щоб допомогти.") == "Я прийшов раніше, щоб допомогти.")
    }

    @Test func aWhWordInAStatementJoins() {
        #expect(SentenceRejoin.text("Він сказав. Що запізниться.") == "Він сказав, що запізниться.")
        #expect(SentenceRejoin.text("Ти вже поїв? Чи ще ні?") == "Ти вже поїв, чи ще ні?")
    }

    @Test func realSentenceEndsStay() {
        for s in ["Я вдома. Що купити?", "Як справи? Що нового?", "Я тут. Який сьогодні день?",
                  "Сьогодні дуже холодно. Візьми теплу куртку.", "Добре. Дякую!", "Hello. What time is it?"] {
            #expect(SentenceRejoin.text(s) == s)
        }
    }

    @Test func aParagraphBreakIsNeverJoined() {
        #expect(SentenceRejoin.text("Якщо буде час.\n\nЯ подзвоню.") == "Якщо буде час.\n\nЯ подзвоню.")
    }

    @Test func spacingAndEverythingElseStayAsTheyWere() {
        #expect(SentenceRejoin.text("Перше речення.  Якщо буде час? Я подзвоню!") == "Перше речення.  Якщо буде час, я подзвоню!")
        #expect(SentenceRejoin.text("") == "")
        #expect(SentenceRejoin.text("Без знаків") == "Без знаків")
    }

    /// The keyboard has typed `before` already: whether its last mark goes, and the next words as they're typed.
    @Test func theKeyboardsBoundary() {
        let j = SentenceRejoin.boundary(before: "Якщо буде час?", next: "Я подзвоню.")
        #expect(j == "я подзвоню.")
        #expect(SentenceRejoin.boundary(before: "Я вдома.", next: "Що купити?") == nil)
        #expect(SentenceRejoin.boundary(before: "Якщо буде час", next: "я подзвоню.") == nil)  // no mark to undo
        #expect(SentenceRejoin.boundary(before: "Перше. Він сказав.", next: "Що запізниться.") == "що запізниться.")
        #expect(SentenceRejoin.boundary(before: "Якщо буде час.\n", next: "Я подзвоню.") == nil)
    }
}
