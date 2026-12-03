import Foundation

/// The parts of the keyboard's autocorrect that are plain logic (tested in the app's tests): which correction
/// is likeliest, English contractions, the user's text replacements. The dictionary itself is UITextChecker's.
enum Autocorrect {
    /// The letter rows as on the keyboard, each with its left offset in key widths (the stagger).
    private static let layouts: [[(row: String, offset: Double)]] = [
        [("qwertyuiop", 0), ("asdfghjkl", 0.5), ("zxcvbnm", 1.5)],
        [("йцукенгшщзх", 0), ("фівапролджє", 0), ("ячсмитьбю", 1)],
    ]

    private static let positions: [Character: (layout: Int, row: Int, x: Double)] = {
        var out: [Character: (Int, Int, Double)] = [:]
        for (l, rows) in layouts.enumerated() {
            for (r, row) in rows.enumerated() {
                for (i, c) in row.row.enumerated() { out[c] = (l, r, Double(i) + row.offset) }
            }
        }
        return out
    }()

    /// Two keys next to each other (same row, or the row above/below within a key's width).
    static func neighbours(_ a: Character, _ b: Character) -> Bool {
        guard a != b, let p = positions[Character(a.lowercased())], let q = positions[Character(b.lowercased())],
              p.layout == q.layout, abs(p.row - q.row) <= 1 else { return false }
        return abs(p.x - q.x) <= (p.row == q.row ? 1 : 1.01)
    }

    /// How unlikely it is that `guess` was meant when `typed` came out. Cheapest: one of a double letter left out
    /// ("helo" for "hello"); then a neighbouring key; then another letter that didn't register; an extra letter
    /// or two swapped letters a bit more; any other letter a whole one.
    static func cost(_ typed: String, _ guess: String) -> Double {
        let a = Array(typed.lowercased()), b = Array(guess.lowercased())
        var d = [[Double]](repeating: [Double](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { d[i][0] = Double(i) * 0.7 }
        for j in stride(from: 0, through: b.count, by: 1) { d[0][j] = Double(j) * 0.5 }
        for i in stride(from: 1, through: a.count, by: 1) {
            for j in stride(from: 1, through: b.count, by: 1) {
                let sub = a[i-1] == b[j-1] ? 0 : neighbours(a[i-1], b[j-1]) ? 0.4 : 1
                let doubled = (j > 1 && b[j-1] == b[j-2]) || (j < b.count && b[j-1] == b[j])
                var best = min(d[i-1][j-1] + sub,
                               d[i-1][j] + 0.7,                    // a letter typed too many
                               d[i][j-1] + (doubled ? 0.3 : 0.5))  // a letter that didn't register
                if i > 1, j > 1, a[i-1] == b[j-2], a[i-2] == b[j-1] { best = min(best, d[i-2][j-2] + 0.7) }
                d[i][j] = best
            }
        }
        return d[a.count][b.count]
    }

    /// The likeliest of the dictionary's guesses for a misspelled word, or nil when none is close enough: one
    /// word, at most a letter longer or shorter, and a slip of about two keys at most. Ties: the dictionary's order.
    static func best(typed: String, guesses: [String]) -> String? {
        let limit = typed.count <= 3 ? 1.0 : 1.6
        return guesses.enumerated()
            .filter { !$0.element.contains(" ") && abs($0.element.count - typed.count) <= 1 }
            .map { (guess: $0.element, cost: cost(typed, $0.element), order: $0.offset) }
            .filter { $0.cost <= limit }
            .min { ($0.cost, $0.order) < ($1.cost, $1.order) }?
            .guess
    }

    /// English words the dictionary passes but the system keyboard fixes: contractions typed without their
    /// apostrophe, and "i" on its own. Only where the bare form isn't a word of its own ("ill", "its", "well",
    /// "lets", "id").
    private static let contractions: [String: String] = [
        "dont": "don't", "cant": "can't", "wont": "won't", "isnt": "isn't", "arent": "aren't", "wasnt": "wasn't",
        "werent": "weren't", "doesnt": "doesn't", "didnt": "didn't", "hasnt": "hasn't", "havent": "haven't",
        "hadnt": "hadn't", "couldnt": "couldn't", "wouldnt": "wouldn't", "shouldnt": "shouldn't",
        "mustnt": "mustn't", "im": "I'm", "ive": "I've", "youre": "you're", "youve": "you've", "youll": "you'll",
        "theyre": "they're", "theyve": "they've", "thats": "that's", "whats": "what's", "theres": "there's",
        "heres": "here's", "wheres": "where's", "i": "I",
    ]

    static func englishFix(_ word: String) -> String? {
        guard let fixed = contractions[word.lowercased()] else { return nil }
        // "Dont" -> "Don't"; I stays capital whatever was typed
        let out = word.first?.isUppercase == true ? fixed.prefix(1).uppercased() + fixed.dropFirst() : fixed
        return out == word ? nil : out
    }

    /// The user's text replacement for a shortcut (Settings › General › Keyboard › Text Replacement), matched
    /// whatever its case. Entries whose input is their text (contact names) aren't replacements.
    static func replacement(for word: String, in entries: [(input: String, text: String)]) -> String? {
        entries.first { $0.input != $0.text && $0.input.caseInsensitiveCompare(word) == .orderedSame }?.text
    }

    /// A word the user's lexicon knows as it is (a contact's name, a replacement's own text): never corrected.
    static func isKnown(_ word: String, in entries: [(input: String, text: String)]) -> Bool {
        entries.contains { $0.text.caseInsensitiveCompare(word) == .orderedSame }
    }
}
