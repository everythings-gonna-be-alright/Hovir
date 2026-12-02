import Foundation

/// Digits as Ukrainian words, for the HolosTTS voice (it has no symbols for digits). Cardinal numbers in the
/// nominative ("30 листопада" -> "тридцять листопада"), decimals with "кома", "%" as "відсотк…". Case and
/// gender agreement with the following word isn't attempted.
enum UkrainianNumbers {
    private static let units = ["нуль", "один", "два", "три", "чотири", "п'ять", "шість", "сім", "вісім", "дев'ять"]
    private static let teens = ["десять", "одинадцять", "дванадцять", "тринадцять", "чотирнадцять", "п'ятнадцять",
                                "шістнадцять", "сімнадцять", "вісімнадцять", "дев'ятнадцять"]
    private static let tens = ["", "", "двадцять", "тридцять", "сорок", "п'ятдесят", "шістдесят", "сімдесят",
                               "вісімдесят", "дев'яносто"]
    private static let hundreds = ["", "сто", "двісті", "триста", "чотириста", "п'ятсот", "шістсот", "сімсот",
                                   "вісімсот", "дев'ятсот"]

    /// One number written in digits ("2026", "1 500").
    static func spell(_ digits: String) -> String {
        let clean = digits.filter(\.isNumber)
        guard let n = Int(clean) else { return digits }
        if n == 0 { return units[0] }
        var parts: [String] = []
        var rest = n
        // (size, forms for 1 / 2-4 / 5+, feminine)
        let scales: [(Int, [String], Bool)] = [
            (1_000_000_000, ["мільярд", "мільярди", "мільярдів"], false),
            (1_000_000, ["мільйон", "мільйони", "мільйонів"], false),
            (1_000, ["тисяча", "тисячі", "тисяч"], true),
        ]
        for (size, forms, feminine) in scales where rest >= size {
            let count = rest / size
            rest %= size
            // "тисяча", "мільйон" alone, without "одна"/"один"
            if count == 1 { parts.append(forms[0]); continue }
            parts.append(triple(count, feminine: feminine))
            parts.append(forms[form(count)])
        }
        if rest > 0 { parts.append(triple(rest, feminine: false)) }
        return parts.joined(separator: " ")
    }

    /// Every number in a text, spelled out: "1,5" -> "один кома п'ять", "3%" -> "три відсотки".
    static func expand(_ text: String) -> String {
        let regex = try! NSRegularExpression(pattern: "\\d{1,3}(?: \\d{3})+(?!\\d)|\\d+(?:[.,]\\d+)?%?")
        let ns = text as NSString
        var out = ""
        var last = 0
        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            var token = ns.substring(with: m.range)
            let percent = token.hasSuffix("%")
            if percent { token.removeLast() }
            var words: String
            var lastNumber = Int(token.filter(\.isNumber)) ?? 0
            if let sep = token.firstIndex(where: { $0 == "," || $0 == "." }) {
                let whole = String(token[..<sep]), fraction = String(token[token.index(after: sep)...])
                words = spell(whole) + " кома " + spell(fraction)
                lastNumber = Int(fraction) ?? 0
                if percent { lastNumber = 2 }  // "три цілих п'ять десятих відсотка": a fraction takes "відсотка"
            } else {
                words = spell(token)
            }
            if percent { words += " " + ["відсоток", "відсотки", "відсотків"][form(lastNumber)] }
            out += words
            last = m.range.location + m.range.length
        }
        return out + ns.substring(from: last)
    }

    /// 1..999
    private static func triple(_ n: Int, feminine: Bool) -> String {
        var parts: [String] = []
        if n >= 100 { parts.append(hundreds[n / 100]) }
        let r = n % 100
        if r >= 10 && r < 20 {
            parts.append(teens[r - 10])
        } else {
            if r >= 20 { parts.append(tens[r / 10]) }
            let u = r % 10
            if u > 0 {
                parts.append(feminine && u == 1 ? "одна" : feminine && u == 2 ? "дві" : units[u])
            }
        }
        return parts.joined(separator: " ")
    }

    /// 0: one (1, 21, 101…), 1: few (2-4, 22-24…), 2: many (0, 5-20, 25…)
    private static func form(_ n: Int) -> Int {
        let r100 = n % 100, r10 = n % 10
        if r100 >= 11 && r100 <= 14 { return 2 }
        if r10 == 1 { return 0 }
        if r10 >= 2 && r10 <= 4 { return 1 }
        return 2
    }
}
