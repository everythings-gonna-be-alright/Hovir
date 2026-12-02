import Foundation

/// Ukrainian text (with stress marks, U+0301 after the stressed vowel) to IPA, as HolosTTS was trained on.
/// A line-by-line port of patriotyk's ipa-uk (MIT; https://github.com/patriotyk/ipa-uk), itself a port of
/// Wiktionary's Module:uk-pronunciation. Checked against the Python package on 220 real sentences
/// (Tests/Fixtures/uk-phonemes-golden.json): keep it a literal port, rule for rule and in the same order.
enum UkrainianIPA {
    static let acute = "\u{301}"
    static let grave = "\u{300}"

    private static let vowelNoI = "aɛɪuɔɐoʊe"
    private static let vowel = vowelNoI + "i"
    private static let consonantNoW = "bdzʒɡɦmnlrpftskxʃj"
    private static let consonant = consonantNoW + "ʋβ̞wʍ"
    private static let palatalizable = "tdsznlrbpʋfɡmkɦxʃʒ"
    private static let voicedObstruent = "[bdzʒɡɦ]"

    /// voiceless -> voiced, in the Python dict's order
    private static let voicing: [(String, String)] = [
        ("p", "b"), ("f", "v"), ("t", "d"), ("tʲ", "dʲ"), ("s", "z"), ("sʲ", "zʲ"), ("ʃ", "ʒ"), ("k", "ɡ"),
        ("x", "ɦ"), ("t͡s", "d͡z"), ("t͡sʲ", "d͡zʲ"), ("t͡ʃ", "d͡ʒ"), ("ʃt͡ʃ", "ʒd͡ʒ"),
    ]

    private static let permSylOnset: Set<String> = [
        "spr", "str", "skr", "spl", "skl", "sp", "st", "sk", "sf", "sx", "pr", "br", "tr", "dr", "kr", "gr",
        "ɦr", "fr", "xr", "pl", "bl", "kl", "gl", "ɦl", "fl", "xl",
    ]

    /// character sequences of three, then two, then one (each map applied in its own order)
    private static let phoneticCharsMap: [[(String, String)]] = [
        [("дзь", "d͡zʲ"), ("тьс", "t͡sʲː")],
        [("дж", "d͡ʒ"), ("дз", "d͡z"), ("дс", "d͡zs"), ("дш", "d͡ʒʃ"), ("дч", "d͡ʒt͡ʃ"), ("дц", "d͡zt͡s"),
         ("тс", "t͡s"), ("тш", "t͡ʃʃ"), ("тч", "t͡ʃː"), ("тц", "t͡sː")],
        [("а", "a"), ("б", "b"), ("в", "ʋ"), ("г", "ɦ"), ("ґ", "ɡ"), ("д", "d"), ("е", "ɛ"), ("є", "jɛ"),
         ("ж", "ʒ"), ("з", "z"), ("и", "ɪ"), ("і", "i"), ("ї", "ji"), ("й", "j"), ("к", "k"), ("л", "l"),
         ("м", "m"), ("н", "n"), ("о", "ɔ"), ("п", "p"), ("р", "r"), ("с", "s"), ("т", "t"), ("у", "u"),
         ("ф", "f"), ("х", "x"), ("ц", "t͡s"), ("ч", "t͡ʃ"), ("ш", "ʃ"), ("щ", "ʃt͡ʃ"), ("ь", "ʲ"),
         ("ю", "ju"), ("я", "ja"), ("’", "j"), (acute, "ˈ"), (grave, "ˌ")],
    ]

    /// Python regex replacements: pattern -> template (\1 written as $1)
    private static let orthographicReplacements: [(String, String)] = [
        ("нтськ", "ньськ"), ("стськ", "ськ"), ("нтст", "нст"), ("стч", "шч"), ("стд", "зд"), ("стс", "сː"),
        ("#зш", "#шː"), ("зш", "жш"), ("#зч", "#шч"), ("зч", "жч"),
        ("([бвгґд])\\1", "$1ː"),
        ("([^д]+)жж", "$1жː"),
        ("([^д]+)зз", "$1зː"),
        ("([йклмнпрстфхцчшщ])\\1", "$1ː"),
        ("дждж", "джː"), ("дздз", "дзː"),
    ]

    static func transcribe(_ input: String) -> String {
        // decompose precomposed graves, lowercase, canonicalize whitespace
        var text = input
            .replacingOccurrences(of: "ѐ", with: "е" + grave).replacingOccurrences(of: "Ѐ", with: "Е" + grave)
            .replacingOccurrences(of: "ѝ", with: "и" + grave).replacingOccurrences(of: "Ѝ", with: "И" + grave)
            .lowercased()
        text = sub("\\s+", " ", text)

        var pronuns: [String] = []
        for word in split(text, "[\\s\\-]+") {
            var p = "#" + word + "#"
            for (pattern, template) in orthographicReplacements { p = sub(pattern, template, p) }
            p = literal("'", "%", p)
            for map in phoneticCharsMap {
                for (key, value) in map { p = literal(key, value, p) }
            }
            // move stress mark, added by the chars map, before the vowel
            p = sub("([aɛiɪuɔ])([ˈˌ])", "$2$1", p)

            // palatalizable consonants before /i/ or /j/ become palatalized
            p = sub("([\(palatalizable)])([ː]?)([ˈˌ⁀]?)i", "$1ʲ$2$3i", p)
            p = sub("([\(palatalizable)])([ː]?)j", "$1ʲ$2", p)
            p = sub("ʲːj", "ʲː", p)
            p = sub("st͡sʲ([ː]?)", "sʲt͡sʲ", p)

            for (voiceless, voiced) in voicing {
                p = sub(voiceless + "(" + voicedObstruent + "+)", voiced + "$1", p)
            }

            p = sub("([tdszn])(.)ʲ", "$1ʲ$2ʲ", p)
            p = sub("([tdsznl])t͡sʲ", "$1ʲt͡sʲ", p)
            p = sub("([tdsznl])d͡zʲ", "$1ʲd͡zʲ", p)
            p = sub("t͡s(.)ʲ", "t͡sʲ$1ʲ", p)
            p = sub("d͡z(.)ʲ", "d͡zʲ$1ʲ", p)
            p = sub("d͡zt͡sʲ", "d͡zʲt͡sʲ", p)
            p = sub("t͡sd͡zʲ", "t͡sʲd͡zʲ", p)

            p = sub("ʒt͡sʲ", "zʲt͡sʲ", p)
            p = sub("t͡ʃt͡sʲ", "t͡sʲː", p)
            p = sub("ʃt͡sʲ", "sʲt͡sʲ", p)
            p = sub("ʃsʲ", "sʲː", p)

            p = sub("zʒ", "ʒː", p)
            p = sub("sʃ", "ʃː", p)
            p = sub("zt͡ʃ", "ʒt͡ʃ", p)
            p = sub("zd͡ʒ", "ʒd͡ʒ", p)
            p = sub("t͡ʒ", "d͡ʒ", p)
            p = sub("t͡z", "d͡z", p)

            p = sub("([^aɛiɪuɔ]+)ʲ([^aɛiɪuɔ]+)ʲ([^aɛiɪuɔ]+)ʲ", "$1$2ʲ$3ʲ", p)

            p = sub("([^ˈˌ⁀])a", "$1ɐ", p)
            p = sub("([^ˈˌ⁀])u", "$1ʊ", p)
            p = sub("ɔ([bdzʒɡɦmnlrpftskxʲʃ͡]+)([ˈˌ⁀][uiʊ])", "o$1$2", p)
            p = sub("([^ˈˌ⁀])[ɛ]", "$1e", p)

            p = literal("⁀", "", p)

            p = sub("([\(vowel)])ʋ([\(consonantNoW)#])", "$1u̯$2", p)
            p = sub("ʋ([ˈˌ]?[ɔuoʊbdzʒɡɦmnlr])", "w$1", p)
            p = sub("ʋ([pftskxʃ])", "ʍ$1", p)

            p = sub("([\(vowel)])j([\(consonantNoW)#])", "$1i̯$2", p)
            p = sub("#j([\(consonantNoW)])", "#i̯$1", p)

            p = literal("%", "", p)
            p = sub("([^#\(vowel)]?[ʲː]*)([ˈˌ])", "$2$1", p)
            p = sub("([^#\(vowel)]͡)([ˈˌ])", "$2$1", p)
            p = onsets(p)
            p = sub("([^#\(vowel)]͡)([ˈˌ])(.ʲ?j)", "$2$1$3", p)
            p = sub("([^#\(vowel)]͡)([ˈˌ])(.ʲ?)", "$1$3$2", p)
            p = sub("#([^#\(vowel)]+)([ˈˌ])", "#$2$1", p)
            p = sub("#([ui]̯)([ˈˌ])", "#$2$1", p)

            p = sub("ʲ?ːʲ", "ʲː", p)
            p = sub("l([^ʲ])", "ɫ$1", p)
            pronuns.append(p)
        }
        return literal("#", "", pronuns.joined(separator: " "))
    }

    /// (3) move the stress over "permanent onset" clusters (st, skr, pl…) — Python's onset_replacement.
    private static func onsets(_ s: String) -> String {
        let regex = cached("(.)(ʲ?)([\(consonant)])(ʲ?)([ˈˌ])([\(consonant)])")
        let ns = s as NSString
        var out = ""
        var last = 0
        for m in regex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            func g(_ i: Int) -> String {
                let r = m.range(at: i)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            }
            let (a, aj, b, bj, stress, c) = (g(1), g(2), g(3), g(4), g(5), g(6))
            if permSylOnset.contains(a + b + c) {
                out += stress + a + aj + b + bj + c
            } else if permSylOnset.contains(b + c) || c == "j" {
                out += a + aj + stress + b + bj + c
            } else {
                out += a + aj + b + bj + stress + c
            }
            last = m.range.location + m.range.length
        }
        out += ns.substring(from: last)
        return out
    }

    // MARK: regex helpers (Python re semantics: replace all, left to right, non-overlapping)

    nonisolated(unsafe) private static var regexes: [String: NSRegularExpression] = [:]
    private static let lock = NSLock()

    private static func cached(_ pattern: String) -> NSRegularExpression {
        lock.lock(); defer { lock.unlock() }
        if let r = regexes[pattern] { return r }
        let r = try! NSRegularExpression(pattern: pattern)
        regexes[pattern] = r
        return r
    }

    private static func sub(_ pattern: String, _ template: String, _ s: String) -> String {
        cached(pattern).stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length),
                                                 withTemplate: template)
    }

    /// Plain replacement by code units, like Python's str/re on code points. Swift's own String replacement
    /// works on whole characters, where "я" + a combining stress mark is one character and "я" never matches.
    private static func literal(_ target: String, _ replacement: String, _ s: String) -> String {
        (s as NSString).replacingOccurrences(of: target, with: replacement, options: .literal,
                                             range: NSRange(location: 0, length: (s as NSString).length))
    }

    private static func split(_ s: String, _ pattern: String) -> [String] {
        let ns = s as NSString
        var parts: [String] = []
        var last = 0
        for m in cached(pattern).matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            parts.append(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
            last = m.range.location + m.range.length
        }
        parts.append(ns.substring(from: last))
        return parts
    }
}
