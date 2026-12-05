import Foundation

/// Quotes and dashes as each language writes them, for the full keyboard (where the field allows smart quotes and
/// dashes): Ukrainian «», German „“, French « » with no-break spaces inside, English “”, from Foundation's locale data;
/// an apostrophe inside a word; two hyphens become a dash, and in Ukrainian a hyphen between spaces a тире.
enum SmartPunctuation {
    /// What a typed " or ' becomes after `before`: an opening quote after a space, the start, or an opening
    /// bracket/quote; else a closing one (for ', an apostrophe).
    static func quote(_ s: String, before: String, lang: String) -> String {
        let prev = before.last
        let opening = prev == nil || prev!.isWhitespace || "([{«„“‘\u{00A0}".contains(prev!)
        if s == "'" { return opening ? "‘" : "’" }
        let locale = Locale(identifier: lang)
        let begin = locale.quotationBeginDelimiter ?? "“", end = locale.quotationEndDelimiter ?? "”"
        let spaced = lang.hasPrefix("fr")
        if opening { return spaced ? begin + "\u{00A0}" : begin }
        return spaced ? "\u{00A0}" + end : end
    }

    struct Replacement: Equatable {
        /// characters before the cursor to take away first
        let delete: Int
        let insert: String
    }

    /// A dash where hyphens were typed: a second hyphen right after one makes "—"; in Ukrainian, a space after a
    /// hyphen that follows a word and a space makes that hyphen a тире ("Київ - " → "Київ — "). nil: type as usual.
    static func dash(typing s: String, before: String, lang: String) -> Replacement? {
        if s == "-", before.hasSuffix("-"), !before.hasSuffix("--") {
            return Replacement(delete: 1, insert: "—")
        }
        if s == " ", lang == "uk", before.hasSuffix(" -"), before.dropLast(2).last.map({ !$0.isWhitespace }) == true {
            return Replacement(delete: 1, insert: "— ")
        }
        return nil
    }
}
