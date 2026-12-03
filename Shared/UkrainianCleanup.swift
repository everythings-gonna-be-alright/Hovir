import UIKit

/// Cleans up Ukrainian dictation with rules and iOS's Ukrainian dictionary, no language model. In the benchmark
/// (Tools/uk-rewrite-bench) this never made up a word, unlike every language model tried (Apple's included,
/// which doesn't support Ukrainian): fillers and repeated words go, spelling and apostrophes are fixed,
/// commas go before що / щоб / бо / але / який…, a capital at the start and a full stop or question mark at the
/// end. Punctuation already in the text is kept. It doesn't resolve self-corrections or know which words are names.
enum UkrainianCleanup {
    static let fillers: Set<String> = ["е", "е-е", "е-е-е", "ее", "еее", "ем", "емм", "м", "мм", "ммм", "гм"]
    static let questionStarts: Set<String> = ["чи", "де", "чому", "хто", "скільки", "куди", "звідки", "навіщо",
                                              "можеш", "можете", "що"]
    static let commaBefore: Set<String> = ["що", "щоб", "бо", "але", "який", "яка", "яке", "які", "якого", "якої",
                                           "яку", "яким", "якій", "куди", "тому"]
    static let commaAfterFirst: Set<String> = ["привіт", "вибач", "добре", "так", "ні", "слухай"]
    private static let ending: Set<Character> = [".", "?", "!", "…"]
    private static let trailing = CharacterSet(charactersIn: ".,!?;:…")

    /// Text written with Cyrillic letters (what the clean-up is for).
    static func isUkrainian(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) }
    }

    /// `spell`: a lowercase word's fix, nil when it's fine (by default iOS's Ukrainian dictionary, `dictionaryFix`).
    static func clean(_ text: String, spell: (String) -> String? = dictionaryFix) -> String {
        // each word with whatever punctuation already follows it
        var tokens: [(word: String, after: String)] = text.split(whereSeparator: \.isWhitespace).map { t in
            let s = String(t)
            let core = s.trimmingCharacters(in: trailing)
            return (core, String(s.dropFirst(core.count)))
        }.filter { !$0.word.isEmpty }
        tokens.removeAll { fillers.contains($0.word.lowercased()) && $0.after.isEmpty }
        if tokens.count > 1, tokens[0].word.lowercased() == "ну" { tokens.removeFirst() }
        // a word or a pair of words said twice in a row
        var kept: [(word: String, after: String)] = []
        for t in tokens {
            if let last = kept.last, last.after.isEmpty, last.word.lowercased() == t.word.lowercased() { kept[kept.count - 1].after = t.after; continue }
            kept.append(t)
            let n = kept.count
            if n >= 4, kept[n-3].after.isEmpty, kept[n-4].word.lowercased() == kept[n-2].word.lowercased(),
               kept[n-3].word.lowercased() == kept[n-1].word.lowercased() {
                kept.removeLast(2)
                kept[kept.count - 1].after = t.after
            }
        }
        guard !kept.isEmpty else { return text }
        // spelling (and apostrophes), the word's capital kept
        for i in kept.indices {
            let w = kept[i].word
            guard let fixed = spell(w.lowercased()) else { continue }
            kept[i].word = w.first?.isUppercase == true ? fixed.prefix(1).uppercased() + fixed.dropFirst() : fixed
        }
        // commas
        let lower = kept.map { $0.word.lowercased() }
        for i in kept.indices.dropFirst() where kept[i-1].after.isEmpty {
            let w = lower[i]
            if commaBefore.contains(w), !(w == "що" && lower[i-1] == "тому") { kept[i-1].after = "," }
            if w == "будь", i + 1 < kept.count, lower[i+1] == "ласка" { kept[i-1].after = "," }
        }
        for i in kept.indices.dropFirst().dropLast() where lower[i] == "ласка" && lower[i-1] == "будь" && kept[i].after.isEmpty {
            kept[i].after = ","
        }
        if kept.count > 1, commaAfterFirst.contains(lower[0]), kept[0].after.isEmpty { kept[0].after = "," }
        // the end: a question by how the last sentence starts, else a full stop
        if let lastMark = kept.last?.after.last, ending.contains(lastMark) {
        } else {
            let start = (kept.indices.dropLast().last { kept[$0].after.last.map(ending.contains) == true } ?? -1) + 1
            let first = lower[start], second = start + 1 < lower.count ? lower[start + 1] : ""
            let question = questionStarts.contains(first) || lower[start...].contains("чи")
                || (first == "а" && (questionStarts.contains(second) || second == "як"))
            kept[kept.count - 1].after = (kept[kept.count - 1].after.hasSuffix(",") ? "" : kept[kept.count - 1].after)
                + (question ? "?" : ".")
        }
        // capitals: the start, and after each sentence's end
        for i in kept.indices where i == 0 || kept[i-1].after.last.map(ending.contains) == true {
            kept[i].word = kept[i].word.prefix(1).uppercased() + kept[i].word.dropFirst()
        }
        return kept.map { $0.word + $0.after }.joined(separator: " ")
    }

    private static let checker = UITextChecker()

    /// iOS's Ukrainian dictionary: a misspelled word's first close guess (also puts back a missing apostrophe).
    /// Careful with names: the first letter never changes ("ірою" isn't "вірою"), and a word of four letters or
    /// fewer only ever gets an apostrophe back ("ірою" isn't "ікрою").
    static func dictionaryFix(_ word: String) -> String? {
        let language = UITextChecker.availableLanguages.first { $0.hasPrefix("uk") } ?? "uk_UA"
        let range = NSRange(location: 0, length: (word as NSString).length)
        guard checker.rangeOfMisspelledWord(in: word, range: range, startingAt: 0, wrap: false,
                                            language: language).location != NSNotFound,
              let guesses = checker.guesses(forWordRange: range, in: word, language: language) else { return nil }
        let bare = { (s: String) in s.replacingOccurrences(of: "ʼ", with: "").replacingOccurrences(of: "’", with: "")
            .replacingOccurrences(of: "'", with: "").lowercased() }
        let pick = guesses.first { g in
            !g.contains(" ") && g.lowercased().first == word.first && distance(g.lowercased(), word) <= 2
                && (word.count > 4 || bare(g) == word)
        }
        return pick.map { $0.replacingOccurrences(of: "ʼ", with: "’").replacingOccurrences(of: "'", with: "’") }
    }

    private static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty else { return b.count }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var prev = row[0]; row[0] = i
            for j in stride(from: 1, through: b.count, by: 1) {
                let cur = row[j]
                row[j] = min(row[j] + 1, row[j-1] + 1, prev + (a[i-1] == b[j-1] ? 0 : 1))
                prev = cur
            }
        }
        return row[b.count]
    }
}
