import Foundation

/// Settings › Voice › Pronunciation: the user's own readings for words the Ukrainian voice says wrong
/// ("аутсорсерів" → "аутсо́рсерів", "Intellias" → "Інте́ліас"). Whole words, any capitals, made before anything
/// else reads the text (numbers, English words, stress), in both Ukrainian voices (Holos, the natural voice).
/// Kept in the app only: the keyboard doesn't speak.
enum Pronunciations {
    static let acute: Character = "\u{301}"
    private static let key = "pronunciations"

    /// newest first; `from` the word as written, `to` how to say it (its stress marked with U+0301)
    static var list: [WordReplacement] {
        get {
            guard let data = UserDefaults.standard.object(forKey: key) as? Data else { return [] }
            return (try? JSONDecoder().decode([WordReplacement].self, from: data)) ?? []
        }
        set {
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key)
        }
    }

    /// The text with the user's readings in it.
    static func apply(_ text: String, _ list: [WordReplacement] = Pronunciations.list) -> String {
        list.isEmpty ? text : Bridge.applyReplacements(text, list)
    }

    /// What audio made ahead of time depends on: a reading added or changed makes it again.
    static func stamp(_ list: [WordReplacement] = Pronunciations.list) -> String {
        list.map { "\($0.from)=\($0.to)" }.joined(separator: "|")
    }

    // MARK: the stress in a reading

    private static let vowels: Set<Character> = Set("аеєиіїоуюяАЕЄИІЇОУЮЯaeiouyAEIOUY")

    /// Whether the voice can stress this letter.
    static func isVowel(_ c: Character) -> Bool { vowels.contains(c) }

    /// The reading without its stress mark.
    static func plain(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.filter { $0 != "\u{301}" }))
    }

    /// Which letter of the plain reading carries the stress (its index among the plain reading's characters).
    static func stressIndex(_ s: String) -> Int? {
        var index = -1
        for scalar in s.unicodeScalars {
            if scalar == "\u{301}" { return index >= 0 ? index : nil }
            if !CharacterSet.nonBaseCharacters.contains(scalar) { index += 1 }
        }
        return nil
    }

    /// The plain reading with its stress on the letter at `index` (a vowel); nil: none.
    static func stressed(_ s: String, at index: Int?) -> String {
        let letters = Array(plain(s))
        guard let index, letters.indices.contains(index), isVowel(letters[index]) else { return String(letters) }
        var out = ""
        for (i, c) in letters.enumerated() {
            out.append(c)
            if i == index { out.unicodeScalars.append("\u{301}") }
        }
        return out
    }
}
