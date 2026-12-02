import Foundation

/// Puts stress marks (U+0301 after the stressed vowel) into Ukrainian text, as ukrainian-word-stress does
/// (MIT; https://github.com/patriotyk/ukrainian-word-stress), on the phone:
/// - the dictionary (2.9 million word forms) when it has one answer;
/// - a word of one vowel is stressed on it;
/// - otherwise (names, new words, and words whose stress depends on grammar, which the Python version settles
///   with a grammar parser) the neural accent model (UkrainianAccentor).
/// On 220 real sentences this agrees with the full Python pipeline on 97% of words.
final class UkrainianStress {
    private let dict: HVStressDict
    private let accentor: UkrainianAccentor?
    /// For words whose stress depends on context: the reading real text uses most (learned offline by running
    /// the full Python pipeline, grammar parser included, over 17,000 news sentences). Lowercased word -> positions.
    private let preferred: [String: [Int]]
    static let acute: Character = "\u{301}"
    private static let vowels: Set<Character> = Set("аеєиіїоуюяАЕЄИІЇОУЮЯ")
    /// letters, joined by an apostrophe inside a word (Мар'яна, п’ять)
    private static let word = try! NSRegularExpression(pattern: "[^\\W\\d_]+(?:['’ʼ][^\\W\\d_]+)*")

    init(dictionary: URL, accentor: UkrainianAccentor? = nil, preferred: [String: [Int]] = UkrainianStress.bundledPreferences) throws {
        dict = try HVStressDict(path: dictionary.path)
        self.accentor = accentor
        self.preferred = preferred
    }

    /// Resources/uk-stress-preferred.json: {"уряду": [3], …}
    static let bundledPreferences: [String: [Int]] = {
        guard let url = Bundle.main.url(forResource: "uk-stress-preferred", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let table = try? JSONDecoder().decode([String: [Int]].self, from: data) else { return [:] }
        return table
    }()

    func apply(_ text: String) -> String {
        let ns = text as NSString
        var out = ""
        var last = 0
        for m in Self.word.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            out += stress(ns.substring(with: m.range))
            last = m.range.location + m.range.length
        }
        return out + ns.substring(from: last)
    }

    private func stress(_ word: String) -> String {
        var scalars = Array(word.unicodeScalars)
        // the author already marked the stress (Wikipedia: Со́няшник): keep it
        if scalars.contains("\u{301}") { return word }
        // the dictionary spells the apostrophe as '
        let key = word.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "ʼ", with: "'")
        var value: Data?
        for candidate in [key, key.lowercased(), Self.pythonTitle(key)] {
            if let v = dict.value(for: candidate) { value = v; break }
        }
        let options = value.map(Self.options) ?? []
        // one answer in the dictionary
        if options.count == 1 {
            for p in oneStress(word, options[0]).sorted(by: >) where p <= scalars.count { scalars.insert("\u{301}", at: p) }
            return Self.string(scalars)
        }
        // one vowel: that's the stressed one
        let vowelIndices = scalars.indices.filter { Self.vowels.contains(Character(scalars[$0])) }
        if vowelIndices.count == 1 && options.isEmpty {
            scalars.insert("\u{301}", at: vowelIndices[0] + 1)
            return Self.string(scalars)
        }
        // several answers: the one real text uses most, when it's known
        if options.count > 1, let p = preferred[word.lowercased()], options.contains(p) {
            for i in oneStress(word, p).sorted(by: >) where i <= scalars.count { scalars.insert("\u{301}", at: i) }
            return Self.string(scalars)
        }
        // unknown, or several answers: the neural model
        if !vowelIndices.isEmpty, let accentor, let i = accentor.stressedIndex(word) {
            scalars.insert("\u{301}", at: min(i + 1, scalars.count))
            return Self.string(scalars)
        }
        return word
    }

    /// The distinct stress options of a dictionary value: one set of positions, or, when the stress depends on
    /// the grammar (records split by 0xFF, positions before 0xFE, tags after), each different set, in order.
    /// Records without positions don't count. Positions are code-point offsets into the word.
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

    /// A single word the dictionary gives two accepted stresses (військо́вої / військово́ї): one of them, the
    /// one the accent model finds likelier; a voice can't stress a word twice. Hyphenated compounds keep one per part.
    private func oneStress(_ word: String, _ positions: [Int]) -> [Int] {
        guard positions.count > 1, !word.contains("-"), let accentor else { return positions }
        return accentor.likeliest(word, among: positions).map { [$0] } ?? [positions[0]]
    }

    private static func string(_ scalars: [Unicode.Scalar]) -> String {
        var s = ""; s.unicodeScalars.append(contentsOf: scalars); return s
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
