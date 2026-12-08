import Foundation

/// English words in Ukrainian text, for the Ukrainian voice: HolosTTS knows only Ukrainian sounds, and Latin letters
/// reached it as they were (Intellias was mumbled or skipped). Each English word is said by misaki's English
/// pronunciation (the English voice's, in the app: no download) and written in Ukrainian letters, as a Ukrainian
/// reader says it, with its stress: Intellias → Інте́ліас, iPhone → А́йфон. Abbreviations are said letter by letter,
/// stressed on the last (IT → айті́, BBC → бібісі́); longer ones with vowels as spelled (NASA → наса).
enum EnglishInUkrainian {
    static let acute: Character = "\u{301}"

    /// runs of Latin letters, joined by an apostrophe inside a word (don't, O'Neil)
    private static let word = try! NSRegularExpression(pattern: "\\p{Latin}+(?:['’]\\p{Latin}+)*")

    /// The text with every English word in Ukrainian letters. `phonemes`: misaki's phonemes for one word.
    static func apply(_ text: String, phonemes: (String) -> String) -> String {
        let ns = text as NSString
        let matches = word.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return text }
        var out = ""
        var last = 0
        for m in matches {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            out += ukrainian(ns.substring(with: m.range), phonemes: phonemes)
            last = m.range.location + m.range.length
        }
        return out + ns.substring(from: last)
    }

    /// One English word in Ukrainian letters.
    static func ukrainian(_ spelling: String, phonemes: (String) -> String) -> String {
        if isAbbreviation(spelling) { return letters(spelling) }
        // a longer abbreviation with vowels is said as it's spelled, as in Ukrainian (НАСА, НАТО, ЮНЕСКО)
        if spelling.count > 1, spelling.allSatisfy(\.isUppercase) { return transliterated(spelling) }
        let p = phonemes(spelling)
        let out = cyrillic(phonemes: p, spelling: spelling)
        return out.isEmpty ? letters(spelling) : out
    }

    /// Said letter by letter: capitals only, up to three letters, or no vowel (IT, BBC, HTML); NASA is a word.
    static func isAbbreviation(_ s: String) -> Bool {
        let letters = s.filter(\.isLetter)
        guard !letters.isEmpty, letters.allSatisfy(\.isUppercase), letters.count > 1 || s.count == 1 else { return false }
        return letters.count <= 3 || !letters.contains { "AEIOUY".contains($0) }
    }

    /// English letters' names as Ukrainians say them
    private static let letterNames: [Character: String] = [
        "A": "ей", "B": "бі", "C": "сі", "D": "ді", "E": "і", "F": "еф", "G": "джі", "H": "ейч", "I": "ай",
        "J": "джей", "K": "кей", "L": "ел", "M": "ем", "N": "ен", "O": "о", "P": "пі", "Q": "к'ю", "R": "ар",
        "S": "ес", "T": "ті", "U": "ю", "V": "ві", "W": "дабл'ю", "X": "екс", "Y": "вай", "Z": "зед",
    ]

    /// An abbreviation letter by letter, one word stressed on its last letter (айті́).
    static func letters(_ s: String) -> String {
        var out = s.uppercased().compactMap { letterNames[$0] }.joined()
        guard let v = out.lastIndex(where: { cyrillicVowels.contains($0) }) else { return out }
        out.insert(acute, at: out.index(after: v))
        return out
    }

    private static let latin: [Character: String] = [
        "a": "а", "b": "б", "c": "к", "d": "д", "e": "е", "f": "ф", "g": "г", "h": "х", "i": "і", "j": "дж",
        "k": "к", "l": "л", "m": "м", "n": "н", "o": "о", "p": "п", "q": "к", "r": "р", "s": "с", "t": "т",
        "u": "у", "v": "в", "w": "в", "x": "кс", "y": "і", "z": "з",
    ]

    /// Letter for letter (UNESCO: унеско); the stress is left to the Ukrainian stress step.
    static func transliterated(_ s: String) -> String {
        s.lowercased().map { latin[$0] ?? "" }.joined()
    }

    private static let cyrillicVowels: Set<Character> = Set("аеєиіїоуюя")

    // MARK: phonemes → letters

    /// misaki's vowels (A eɪ, I aɪ, O oʊ, Q əʊ, W aʊ, Y ɔɪ: one symbol each)
    private static let vowels: Set<Character> = Set("AIOQWYaiuæɑɒɔəɛɜɪʊʌᵻɐᵊ")
    private static let consonants: [Character: String] = [
        "b": "б", "d": "д", "f": "ф", "h": "г", "k": "к", "l": "л", "m": "м", "n": "н", "p": "п", "s": "с",
        "t": "т", "T": "т", "ɾ": "т", "v": "в", "w": "в", "z": "з", "ð": "д", "θ": "т", "ɡ": "ґ", "g": "ґ",
        "ɹ": "р", "r": "р", "ʃ": "ш", "ʒ": "ж", "ʧ": "ч", "ʤ": "дж", "ŋ": "нг", "x": "х",
    ]
    /// a vowel on its own (schwa and ʌ: see `cyrillic`)
    private static let plain: [Character: String] = [
        "A": "ей", "I": "ай", "O": "о", "Q": "о", "W": "ау", "Y": "ой", "a": "а", "ɑ": "а", "ɐ": "а",
        "æ": "е", "ɛ": "е", "ɜ": "е", "i": "і", "ɪ": "і", "ᵻ": "і", "u": "у", "ʊ": "у", "ɔ": "о", "ɒ": "о",
    ]
    /// a vowel after й (j): я, ю, є, ї, йо
    private static let iotated: [Character: String] = [
        "A": "єй", "I": "яй", "O": "йо", "Q": "йо", "W": "яу", "Y": "йой", "a": "я", "ɑ": "я", "ɐ": "я", "ʌ": "я",
        "æ": "є", "ɛ": "є", "ɜ": "є", "ə": "я", "ᵊ": "о", "i": "ї", "ɪ": "ї", "ᵻ": "ї", "u": "ю", "ʊ": "ю",
        "ɔ": "йо", "ɒ": "йо",
    ]
    /// schwa and ʌ follow the spelling where it lines up (London: Ло́ндон, not Ла́ндан)
    private static let spelled: [Character: String] = ["a": "а", "e": "е", "i": "і", "o": "о", "u": "у", "y": "і"]

    /// misaki's phonemes of one word in Ukrainian letters, the first primary stress marked (U+0301 after its vowel).
    static func cyrillic(phonemes: String, spelling: String) -> String {
        let ph = Array(phonemes.filter { vowels.contains($0) || consonants[$0] != nil || $0 == "j" || $0 == "ˈ" })
        // the spelling's vowel groups, taken one per vowel sound when the counts agree
        let groups = spelling.lowercased().split { !"aeiouy".contains($0) }.map { $0.first! }
        let aligned = groups.count == ph.filter { vowels.contains($0) }.count
        var vowelIndex = 0
        var out = ""
        var stressNext = false, stressed = false

        func vowel(_ symbol: Character, afterJ: Bool, next: Character?) {
            var letters: String
            if afterJ {
                letters = iotated[symbol] ?? "й"
                // an apostrophe between a lip consonant or р and я, ю, є, ї (комп'ютер)
                if let l = out.last, "бпвмфр".contains(l), let f = letters.first, "яюєї".contains(f) { out += "'" }
            } else if symbol == "ə" || symbol == "ᵊ" || symbol == "ʌ" {
                if aligned, let s = spelled[groups[vowelIndex]] { letters = symbol == "ʌ" && s != "о" ? "а" : s }
                else { letters = symbol == "ʌ" ? "а" : (next == "ɹ" || symbol == "ᵊ" ? "е" : "а") }
            } else if symbol == "ɑ", aligned, groups[vowelIndex] == "o" {
                letters = "о"   // American o (Thompson: То́мпсон, not Та́мпсон)
            } else {
                letters = plain[symbol] ?? ""
                // і straight after a vowel is ї (Гаваї)
                if letters == "і", let l = out.last, cyrillicVowels.contains(l) { letters = "ї" }
            }
            if stressNext && !stressed, let v = letters.firstIndex(where: { cyrillicVowels.contains($0) }) {
                letters.insert(acute, at: letters.index(after: v))
                stressed = true
            }
            stressNext = false
            out += letters
            vowelIndex += 1
        }

        var i = 0
        while i < ph.count {
            let c = ph[i]
            let next = i + 1 < ph.count ? ph[i + 1] : nil
            if c == "ˈ" {
                stressNext = true
            } else if c == "j" {
                // й with the vowel after it (a stress mark between them kept)
                var k = i + 1
                if k < ph.count, ph[k] == "ˈ" { stressNext = true; k += 1 }
                if k < ph.count, vowels.contains(ph[k]) {
                    vowel(ph[k], afterJ: true, next: k + 1 < ph.count ? ph[k + 1] : nil)
                    i = k
                } else {
                    out += "й"
                }
            } else if vowels.contains(c) {
                vowel(c, afterJ: false, next: next)
            } else if c == "ŋ", next == "k" || next == "ɡ" || next == "g" {
                out += "н"   // ŋk, ŋg: нк, нг (сінк, not сінгк)
            } else if let l = consonants[c] {
                out += l
            }
            i += 1
        }
        // a plural's or a name's final s said z is written с, as in Ukrainian (Intellias: Інте́ліас)
        if out.hasSuffix("з"), spelling.lowercased().hasSuffix("s") { out = out.dropLast() + "с" }
        guard let first = spelling.first, first.isUppercase, let f = out.first else { return out }
        return f.uppercased() + out.dropFirst()
    }
}
