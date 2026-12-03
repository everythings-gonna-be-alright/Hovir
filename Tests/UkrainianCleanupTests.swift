import Foundation
import Testing
@testable import Hovir

/// The Ukrainian clean-up (rules, no language model): the benchmark's winner without the punctuation model.
@MainActor
struct UkrainianCleanupTests {
    /// a dictionary that knows these fixes only (the real one is iOS's; see `benchmarkCases`)
    private func clean(_ s: String) -> String {
        UkrainianCleanup.clean(s) { w in
            ["пятниці": "п’ятниці", "роспізнавання": "розпізнавання", "прегляд": "перегляд"][w]
        }
    }

    @Test func punctuationCapitalAndEnd() {
        #expect(clean("я думаю що нам треба перенести дзвінок") == "Я думаю, що нам треба перенести дзвінок.")
        #expect(clean("хотів подзвонити але не встиг") == "Хотів подзвонити, але не встиг.")
        #expect(clean("ми запізнимося тому що на дорозі затор") == "Ми запізнимося, тому що на дорозі затор.")
    }

    @Test func questions() {
        #expect(clean("де ти залишив документи") == "Де ти залишив документи?")
        // no comma before "чи": in mid-sentence it's often "or" ("чай чи кава")
        #expect(clean("а як ти думаєш чи варто купувати") == "А як ти думаєш чи варто купувати?")
    }

    @Test func fillersAndRepeats() {
        #expect(clean("е-е я буду трохи пізніше") == "Я буду трохи пізніше.")
        #expect(clean("будь ласка будь ласка не забудь ключі") == "Будь ласка, не забудь ключі.")
        #expect(clean("я я не впевнений") == "Я не впевнений.")
    }

    @Test func spellingAndApostrophes() {
        #expect(clean("надішли мені будь ласка документи до пятниці") == "Надішли мені, будь ласка, документи до п’ятниці.")
        #expect(clean("тестовий фрагмент для роспізнавання") == "Тестовий фрагмент для розпізнавання.")
    }

    /// Short words (often names) only ever get an apostrophe back: iOS's dictionary would turn the name "ірою"
    /// into "ікрою" (caviar).
    @Test func shortWordsKeepTheirLetters() {
        #expect(UkrainianCleanup.clean("ми з ірою їдемо") == "Ми з ірою їдемо.")
    }

    /// Punctuation the text already has is kept, not doubled.
    @Test func alreadyPunctuated() {
        #expect(clean("Привіт, як справи?") == "Привіт, як справи?")
    }

    /// All the benchmark's cases through the real iOS dictionary: never a made-up word, most of them right.
    @Test func benchmarkCases() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let rows = try String(contentsOf: root.appendingPathComponent("Tools/uk-rewrite-bench/cases.tsv"), encoding: .utf8)
            .split(separator: "\n").dropFirst().map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
        let words = { (s: String) in Set(s.lowercased().replacingOccurrences(of: "ʼ", with: "’")
            .split { !$0.isLetter && $0 != "’" && $0 != "-" }.map(String.init)) }
        var exact = 0
        for r in rows {
            let out = UkrainianCleanup.clean(r[2])
            let invented = words(out).subtracting(words(r[2])).subtracting(words(r[3]))
            #expect(invented.isEmpty, "\(r[0]): \(out)")
            if out == r[3] { exact += 1 }
        }
        #expect(exact >= 20, "exact: \(exact) of \(rows.count)")
    }
}
