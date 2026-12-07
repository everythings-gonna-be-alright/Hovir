import Foundation

/// A sentence the recognizer closed at a pause, put back together: tinyasr ends a sentence where its end-of-turn head
/// says so at a pause, and a clause like "Якщо буде час" comes out with "?" or "." (Tools/asr-bench/punct.sh: 7-18% of
/// commas at a 0.7 s pause). Where the words can't stand as a sentence of their own, the mark becomes a comma and the
/// next word lowercase: after a clause opened by якщо / хоча / бо…, before який / щоб / бо…, before що / де / коли… in
/// a statement, and "…? Чи …?" after a yes/no question. Ukrainian words; any other text passes unchanged. Never
/// across a line break (a paragraph is meant), and only "?" and "." (never "!" or "…"). The rule as measured in
/// punct.py's `rejoin`: commas typed as "?" at a 0.7 s pause 7.4% -> 3.7%, no real sentence end joined.
enum SentenceRejoin {
    /// a clause opened by one of these can't stand alone: what follows its "?" / "." belongs to it
    static let subordinate: Set<String> = ["якщо", "хоча", "хоч", "оскільки", "поки", "доки", "щойно", "бо", "щоб",
                                           "аби", "якби"]
    static let subordinatePairs: Set<[String]> = [["як", "тільки"], ["перш", "ніж"], ["тому", "що"],
                                                  ["після", "того"], ["для", "того"]]
    /// these open a dependent clause after a comma; a sentence of their own only as a question
    static let relative: Set<String> = ["бо", "щоб", "аби", "який", "яка", "яке", "які", "якого", "якої", "яку",
                                        "яким", "якій", "яких", "якими", "котрий", "котра", "котре", "котрі"]
    static let wh: Set<String> = ["що", "де", "коли", "як", "куди", "звідки", "чому", "скільки", "чи", "ніж"]
    static let questionStart: Set<String> = ["що", "де", "коли", "як", "куди", "звідки", "чому", "скільки", "чи",
                                             "хто", "навіщо", "який", "яка", "яке", "які", "котра", "невже", "хіба"]

    /// The whole text with its broken sentences joined; everything else (spacing, other marks) as it was.
    static func text(_ s: String) -> String {
        var parts = sentences(s)
        guard parts.count > 1 else { return s }
        var head = parts[0].body   // the sentence being built: its first words decide
        for i in 1..<parts.count {
            let prev = parts[i - 1], cur = parts[i]
            if !prev.gap.contains(where: \.isNewline),
               shouldJoin(head, prev.mark, cur.body, cur.mark.isEmpty ? "." : cur.mark) {
                parts[i - 1].mark = ","
                parts[i].body = lowerFirst(cur.body)
            } else {
                head = cur.body
            }
        }
        return parts.map { $0.body + $0.mark + $0.gap }.joined()
    }

    /// The keyboard typed `before` already (this dictation's text, right before the cursor) and `next` comes now:
    /// nil, or `next` as it's to be typed after `before`'s last mark has been made a comma.
    static func boundary(before: String, next: String) -> String? {
        guard let last = before.last, last == "?" || last == ".",
              let open = sentences(before).last(where: { !$0.body.isEmpty }), open.mark == String(last),
              let first = sentences(next).first else { return nil }
        // the sentence `before` ends with, from where it starts (joined ones included: their marks are commas now)
        return shouldJoin(open.body, open.mark, first.body, first.mark.isEmpty ? "." : first.mark) ? lowerFirst(next) : nil
    }

    private struct Part { var body: String; var mark: String; var gap: String }

    /// Sentences: the words, the end mark ("?", ".", "?!"…, or "" at the end), and the whitespace after it.
    private static func sentences(_ s: String) -> [Part] {
        var out: [Part] = [], body = "", mark = "", gap = ""
        for c in s {
            if c.isWhitespace && !mark.isEmpty {
                gap.append(c)
            } else if ".?!…".contains(c) {
                if !gap.isEmpty { out.append(Part(body: body, mark: mark, gap: gap)); body = ""; mark = ""; gap = "" }
                mark.append(c)
            } else {
                if !gap.isEmpty { out.append(Part(body: body, mark: mark, gap: gap)); body = ""; mark = ""; gap = "" }
                else if !mark.isEmpty { body += mark; mark = "" }   // "3.5", "т.д": not an end
                body.append(c)
            }
        }
        out.append(Part(body: body, mark: mark, gap: gap))
        return out.filter { !$0.body.isEmpty || !$0.mark.isEmpty || !$0.gap.isEmpty }
    }

    private static func firstWords(_ s: String, _ n: Int = 2) -> [String] {
        var words: [String] = [], word = ""
        for c in s.lowercased() {
            if c.isLetter || c.isNumber || "'’ʼ".contains(c) { word.append(c) }
            else if !word.isEmpty { words.append(word); word = ""; if words.count == n { return words } }
        }
        if !word.isEmpty { words.append(word) }
        return Array(words.prefix(n))
    }

    /// s1 + m1 ("?" / ".") then s2 + m2: one sentence the recognizer closed at a pause?
    static func shouldJoin(_ s1: String, _ m1: String, _ s2: String, _ m2: String) -> Bool {
        guard m1 == "?" || m1 == "." else { return false }
        let a = firstWords(s1), b = firstWords(s2)
        guard let a0 = a.first, let b0 = b.first else { return false }
        if subordinate.contains(a0) || subordinatePairs.contains(a) { return true }
        if relative.contains(b0) { return !(m2 == "?" && m1 == ".") }
        if wh.contains(b0) {
            if m2 != "?" { return true }
            return b0 == "чи" && m1 == "?" && !questionStart.contains(a0)
        }
        return false
    }

    private static func lowerFirst(_ s: String) -> String {
        guard let i = s.firstIndex(where: \.isLetter) else { return s }
        return s[..<i] + s[i].lowercased() + s[s.index(after: i)...]
    }
}
