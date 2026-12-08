import Foundation

/// Puts stress marks (U+0301 after the stressed vowel) into Ukrainian text, for both Ukrainian voices:
/// - the stress dictionary (ukrainian-word-stress, MIT: 2.9 million word forms; downloaded with either voice) where
///   every reading it lists for a word stresses the same vowel;
/// - everything else from tinyAccent (Apache-2.0; https://github.com/314rock/TinyAccentor), its open-data model
///   (Wiktionary and Wikipedia, CC BY-SA 4.0; in the app; scripts/build-tinyaccent.sh), which reads each word in its
///   sentence: words whose stress depends on it (го́ри / гори́), names, loanwords (аутсо́рсерів), and every word
///   while the dictionary isn't here.
/// Stress the author marked is kept; a word of one vowel is stressed on it, as in the text HolosTTS learned from.
/// On 31,647 words of stressed audiobook text (Tools/tts-bench/stress_bench.py): 96.6% right; tinyAccent alone
/// 96.0%; what this replaced (the dictionary, then a character model and a table of preferred readings) 93.0%,
/// 79.5% on words the dictionary lacks.
final class UkrainianStress: @unchecked Sendable {
    private let model: TinyAccentModel
    private let dict: HVStressDict?
    private static let vowels: Set<Unicode.Scalar> = Set("аеєиіїоуюяАЕЄИІЇОУЮЯ".unicodeScalars)
    /// letters, joined by an apostrophe inside a word (Мар'яна, п’ять)
    private static let word = try! NSRegularExpression(pattern: "[^\\W\\d_]+(?:['’ʼ][^\\W\\d_]+)*")

    /// `dictionary`: stress.trie, or nil while it isn't downloaded (tinyAccent alone).
    init(dictionary: URL?) throws {
        guard let model = TinyAccentModel.shared() else { throw HolosTTS.Failure(message: "stress model missing from the app") }
        self.model = model
        dict = try dictionary.map { try HVStressDict(path: $0.path) }
    }

    var hasDictionary: Bool { dict != nil }

    func apply(_ text: String) -> String {
        model.apply(dict == nil ? text : fromDictionary(text))
    }

    /// The words the dictionary gives one stress, marked (tinyAccent keeps marks and fills in the rest).
    private func fromDictionary(_ text: String) -> String {
        let ns = text as NSString
        var out = ""
        var last = 0
        for m in Self.word.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let w = ns.substring(with: m.range)
            out += stressed(w) ?? w
            last = m.range.location + m.range.length
        }
        return out + ns.substring(from: last)
    }

    /// The word with the dictionary's stress, if one position is stressed in every reading it lists (Ярослав: one
    /// reading allows Яро́слав and Яросла́в, the others only Яросла́в); nil otherwise: tinyAccent decides.
    private func stressed(_ word: String) -> String? {
        guard let dict else { return nil }
        var scalars = Array(word.unicodeScalars)
        if scalars.contains("\u{301}") { return nil }  // the author's (Wikipedia: Со́няшник)
        // the dictionary spells the apostrophe as '
        let key = word.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "ʼ", with: "'")
        guard let value = [key, key.lowercased(), Self.pythonTitle(key)].lazy.compactMap({ dict.value(for: $0) }).first else { return nil }
        let options = Self.options(value)
        guard let first = options.first else { return nil }
        let common = options.dropFirst().reduce(Set(first)) { $0.intersection($1) }
        guard common.count == 1, let p = common.first,
              p > 0, p <= scalars.count, Self.vowels.contains(scalars[p - 1]) else { return nil }
        scalars.insert("\u{301}", at: p)
        var s = ""; s.unicodeScalars.append(contentsOf: scalars); return s
    }

    /// The distinct stress options of a dictionary value: one set of positions, or, when the stress depends on
    /// the grammar (records split by 0xFF, positions before 0xFE, tags after), each different set, in order.
    /// Records without positions don't count. Positions are code-point offsets into the word (the mark goes there).
    static func options(_ value: Data) -> [[Int]] {
        let bytes = [UInt8](value)
        guard bytes.contains(0xFF) else { return bytes.isEmpty ? [] : [bytes.map(Int.init)] }
        var out: [[Int]] = []
        for record in bytes.split(separator: 0xFF, omittingEmptySubsequences: true) {
            let accents = record.prefix { $0 != 0xFE }.map(Int.init)
            if !accents.isEmpty && !out.contains(accents) { out.append(accents) }
        }
        return out
    }

    /// Python's str.title(): a letter after a non-letter is uppercased (so "мар'яна" -> "Мар'Яна"), the rest lowercased.
    static func pythonTitle(_ s: String) -> String {
        var out = ""
        var previousCased = false
        for ch in s {
            let isLetter = ch.isLetter
            out += isLetter ? (previousCased ? String(ch).lowercased() : String(ch).uppercased()) : String(ch)
            previousCased = isLetter
        }
        return out
    }
}

/// tinyAccent's model (8.8 MB in the app, ~45 MB in memory), loaded once while anyone holds it: both voices share it.
/// Its accentuator is thread-safe (Rust Send + Sync).
final class TinyAccentModel: @unchecked Sendable {
    private let handle: OpaquePointer

    init(model: URL) throws {
        let bytes = try Data(contentsOf: model)
        guard let h = bytes.withUnsafeBytes({ tinyaccent_new($0.bindMemory(to: UInt8.self).baseAddress, $0.count) }) else {
            throw HolosTTS.Failure(message: "stress model unreadable")
        }
        handle = h
    }

    deinit { tinyaccent_free(handle) }

    nonisolated(unsafe) private static weak var loaded: TinyAccentModel?
    private static let lock = NSLock()

    static func shared() -> TinyAccentModel? {
        lock.lock(); defer { lock.unlock() }
        if let loaded { return loaded }
        guard let url = Bundle.main.url(forResource: "tinyaccent-standard-v2", withExtension: "tacc"),
              let made = try? TinyAccentModel(model: url) else { return nil }
        loaded = made
        return made
    }

    /// The text with stress marks; nothing else changes (letters, case, apostrophes, punctuation, marks already there).
    func apply(_ text: String) -> String {
        guard !text.isEmpty, let out = text.withCString({ tinyaccent_accentuate(handle, $0) }) else { return text }
        defer { tinyaccent_string_free(out) }
        return String(cString: out)
    }
}
