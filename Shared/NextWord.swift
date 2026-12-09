import Foundation

/// Next-word suggestions for the keyboard's strip (when no word is being typed): which words most likely follow the
/// sentence so far. A model per language, built from Tatoeba's sentences (CC BY 2.0 FR) by Tools/predict/build.py,
/// read straight from its memory-mapped file (the keyboard has little memory), plus what this user types after which
/// words (NextWordMemory, on the phone only).
enum NextWord {
    /// Lowercase words as the model was built from them: apostrophes as ', numbers <num>, Tatoeba's stock names
    /// <name>. Must match Tools/predict/build.py's tokens().
    static func tokens(_ text: String) -> [String] {
        let s = text.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "ʼ", with: "'")
        let ns = s as NSString
        return word.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            let w = ns.substring(with: m.range).lowercased()
            return w.first?.isNumber == true ? "<num>" : names.contains(w) ? "<name>" : w
        }
    }

    /// The contexts the next word is looked up by, longest first: the last two words ("<s>" at a sentence's start
    /// counts as one), then the last one. Must match build.py's contexts().
    static func contexts(_ tokens: [String]) -> [String] {
        let prev = ["<s>"] + tokens
        return (prev.count >= 2 ? [prev.suffix(2).joined(separator: " ")] : []) + [prev.last!]
    }

    /// The sentence being typed, when its last word is finished (the text ends with a space): its words, empty at a
    /// sentence's start; nil while a word is being typed or right after punctuation that isn't a sentence end.
    static func sentence(before text: String) -> [String]? {
        guard let last = text.last else { return [] }
        guard last.isWhitespace else { return nil }
        let start = text.lastIndex { ".!?…\n".contains($0) }.map { text.index(after: $0) } ?? text.startIndex
        return tokens(String(text[start...]))
    }

    /// Completions of the word being typed, best first: words the sentence makes likely (the user's, then the
    /// model's) that start with it, then the dictionary's, the more common words first (`rank`: lower is more
    /// common; unknown words after, in the dictionary's order). Never the word itself, never twice.
    static func completions(prefix: String, contextual: [String], dictionary: [String], rank: (String) -> Int?) -> [String] {
        let p = prefix.lowercased()
        var out: [String] = []
        func add(_ w: String) {
            let l = w.lowercased()
            guard l.hasPrefix(p), l != p, !out.contains(where: { $0.lowercased() == l }) else { return }
            out.append(w)
        }
        contextual.forEach(add)
        dictionary.enumerated()
            .sorted { (rank($0.element.lowercased()) ?? .max, $0.offset) < (rank($1.element.lowercased()) ?? .max, $1.offset) }
            .forEach { add($0.element) }
        return out
    }

    /// FNV-1a 64 of a context's UTF-8 (build.py's fnv()).
    static func key(_ context: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in context.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
        return h
    }

    private static let word = try! NSRegularExpression(pattern: "[^\\W\\d_]+(?:['’ʼ-][^\\W\\d_]+)*|\\d+(?:[.,]\\d+)?")
    private static let names: Set<String> = ["tom", "mary", "john", "alice", "tomás", "maría", "marie", "maria", "jean",
                                             "том", "мері", "томові", "тома", "томом", "джон", "тому"]
}

/// One language's model file: words, then contexts (by key) with their likeliest next words. See build.py.
struct NextWordModel {
    private let data: Data
    private let words: [String]
    /// a word (lowercase) -> its place in the file: the files list words most common first
    private let ranks: [String: Int]
    private let entries: Int
    private let start: Int
    static let entrySize = 14

    init?(data: Data) {
        guard data.count >= 16, data.prefix(4) == Data("HVNG".utf8) else { return nil }
        func u32(_ at: Int) -> Int { Int(UInt32(littleEndian: data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: at, as: UInt32.self) })) }
        guard u32(4) == 1 else { return nil }
        let count = u32(8)
        var words: [String] = []
        words.reserveCapacity(count)
        var i = 16
        for _ in 0..<count {
            guard let end = data[i...].firstIndex(of: 0) else { return nil }
            words.append(String(decoding: data[i..<end], as: UTF8.self))
            i = end + 1
        }
        guard data.count - i == u32(12) * Self.entrySize else { return nil }
        self.data = data
        self.words = words
        ranks = Dictionary(words.enumerated().map { ($1.lowercased(), $0) }, uniquingKeysWith: min)
        entries = u32(12)
        start = i
    }

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        self.init(data: data)
    }

    /// How common a word is among the model's (0: the most common), or nil if it has none.
    func rank(_ word: String) -> Int? { ranks[word.lowercased()] }

    /// The likeliest next words after one context ("w1 w2", "w1" or "<s>"), as usually written.
    func next(after context: String) -> [String] {
        let key = NextWord.key(context)
        var lo = 0, hi = entries - 1
        return data.withUnsafeBytes { raw -> [String] in
            while lo <= hi {
                let mid = (lo + hi) / 2, at = start + mid * Self.entrySize
                let k = UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: at, as: UInt64.self))
                if k == key {
                    return (0..<3).compactMap { j in
                        let id = Int(UInt16(littleEndian: raw.loadUnaligned(fromByteOffset: at + 8 + 2 * j, as: UInt16.self)))
                        return id == 0xFFFF || id >= words.count ? nil : words[id]
                    }
                }
                if k < key { lo = mid + 1 } else { hi = mid - 1 }
            }
            return []
        }
    }

    /// Up to `limit` words after the sentence so far: the two-word context's, then the one-word context's.
    func next(after tokens: [String], limit: Int = 3) -> [String] {
        var out: [String] = []
        for c in NextWord.contexts(tokens) {
            for w in next(after: c) where !out.contains(where: { $0.lowercased() == w.lowercased() }) { out.append(w) }
        }
        return Array(out.prefix(limit))
    }
}

/// What this user types after which words, on the phone only (Bridge.nextWordMemoryURL, in the App Group: both
/// keyboards share it, Settings can forget it): a word typed at least twice after a context comes before the model's
/// suggestions there. Small: the most recently used contexts are kept, the rest forgotten.
final class NextWordMemory {
    private let url: URL?
    private var counts: [String: [String: Int]] = [:]
    /// contexts, most recently used last
    private var order: [String] = []
    private var unsaved = 0
    static let maxContexts = 4000
    /// how often a word must have followed a context to be suggested there
    static let minCount = 2

    init(url: URL?) {
        self.url = url
        if let url, let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            counts = saved.counts
            order = saved.order.filter { counts[$0] != nil }
        }
    }

    private struct Saved: Codable { var counts: [String: [String: Int]]; var order: [String] }

    /// `word` (as written) was typed after the sentence's `tokens`.
    func learn(_ word: String, after tokens: [String]) {
        guard word.count >= 2 || word.lowercased() == "i", !word.contains(where: \.isNumber) else { return }
        for c in NextWord.contexts(tokens) {
            counts[c, default: [:]][word, default: 0] += 1
            order.removeAll { $0 == c }
            order.append(c)
        }
        while order.count > Self.maxContexts { counts[order.removeFirst()] = nil }
        unsaved += 1
        if unsaved >= 5 { save() }
    }

    /// Takes one `learn` back (an autocorrection the user undid: the corrected word wasn't what they meant).
    func unlearn(_ word: String, after tokens: [String]) {
        for c in NextWord.contexts(tokens) {
            guard let n = counts[c]?[word] else { continue }
            counts[c]?[word] = n > 1 ? n - 1 : nil
            if counts[c]?.isEmpty == true { counts[c] = nil; order.removeAll { $0 == c } }
        }
        unsaved += 1
    }

    /// Words typed often enough after this sentence's contexts, most frequent first, longest context first.
    func next(after tokens: [String]) -> [String] {
        var out: [String] = []
        for c in NextWord.contexts(tokens) {
            for (w, _) in (counts[c] ?? [:]).filter({ $0.value >= Self.minCount }).sorted(by: { ($0.value, $1.key) > ($1.value, $0.key) })
            where !out.contains(where: { $0.lowercased() == w.lowercased() }) {
                out.append(w)
            }
        }
        return out
    }

    func save() {
        guard let url, let data = try? JSONEncoder().encode(Saved(counts: counts, order: order)) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        unsaved = 0
    }

    /// A word the keyboard suggests from the user's typing: `word` after `context` (one word, or "<s>": a sentence's
    /// start), typed there `count` times.
    struct Learned: Hashable, Identifiable {
        let context: String
        let word: String
        let count: Int
        var id: String { context + "\u{1}" + word }
        var startsSentence: Bool { context == "<s>" }
    }

    /// What's suggested from the user's typing (Settings › Keyboard › Learned Words): each word after the one word
    /// before it (every word is learned after the two words before it too: listed once), most used first.
    func learned() -> [Learned] {
        counts.filter { !$0.key.contains(" ") }
            .flatMap { c, words in words.filter { $0.value >= Self.minCount }.map { Learned(context: c, word: $0.key, count: $0.value) } }
            .sorted { ($0.count, $1.word, $1.context) > ($1.count, $0.word, $0.context) }
    }

    /// No longer suggests `word` after `context` (and after any two words ending with it); saved at once.
    func forget(_ word: String, after context: String) {
        for c in counts.keys where c == context || c.hasSuffix(" " + context) {
            counts[c]?[word] = nil
            if counts[c]?.isEmpty == true { counts[c] = nil; order.removeAll { $0 == c } }
        }
        save()
    }

    /// Forget everything (Settings: reset).
    func clear() {
        counts = [:]
        order = []
        if let url { try? FileManager.default.removeItem(at: url) }
    }
}
