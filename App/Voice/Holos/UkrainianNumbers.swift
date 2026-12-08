import Foundation

/// Digits as Ukrainian words, for the HolosTTS voice (it has no symbols for digits). Dates and years are ordinal,
/// in the case around them ("з 15 березня 2027 року" -> "з п'ятнадцятого березня дві тисячі двадцять сьомого
/// року", "у 2027 році", "2-й"); other numbers cardinal in the nominative, decimals with "кома", "%" as
/// "відсотк…". Case and gender agreement of other numbers with the following word isn't attempted.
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

    /// Every number in a text, spelled out: "1,5" -> "один кома п'ять", "3%" -> "три відсотки", dates and years
    /// as ordinals.
    static func expand(_ text: String) -> String {
        let text = ordinals(text)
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

    // MARK: ordinals

    /// The forms an ordinal takes here: its nominative by gender, and the cases dates and years come in.
    enum Form { case masculine, neuter, feminine, genitive, locative, instrumental }

    private static let unitStems = ["", "перш", "друг", "трет", "четверт", "п'ят", "шост", "сьом", "восьм", "дев'ят"]
    private static let teenStems = ["десят", "одинадцят", "дванадцят", "тринадцят", "чотирнадцят", "п'ятнадцят",
                                    "шістнадцят", "сімнадцят", "вісімнадцят", "дев'ятнадцят"]
    private static let tenStems = ["", "", "двадцят", "тридцят", "сороков", "п'ятдесят", "шістдесят", "сімдесят",
                                   "вісімдесят", "дев'яност"]
    private static let hundredStems = ["", "сот", "двохсот", "трьохсот", "чотирьохсот", "п'ятисот", "шестисот",
                                       "семисот", "восьмисот", "дев'ятисот"]
    /// how many thousands, in a compound (двохтисячний)
    private static let thousandCounts = ["", "", "двох", "трьох", "чотирьох", "п'яти", "шести", "семи", "восьми", "дев'яти"]

    /// An ordinal: only its last word is ordinal ("дві тисячі двадцять сьомого"), as Ukrainian says it.
    static func ordinal(_ n: Int, _ form: Form) -> String {
        guard n > 0, n < 1_000_000 else { return spell(String(n)) }
        var prefix = 0
        let stem: String
        if n % 1000 == 0 {
            let count = n / 1000
            guard count < 10 else { return spell(String(n)) }
            stem = thousandCounts[count] + "тисячн"
        } else if n % 100 == 0 {
            prefix = n - n % 1000
            stem = hundredStems[(n % 1000) / 100]
        } else {
            let r = n % 100
            prefix = n - r
            if r < 10 { stem = unitStems[r] }
            else if r < 20 { stem = teenStems[r - 10] }
            else if r % 10 == 0 { stem = tenStems[r / 10] }
            else { prefix += r - r % 10; stem = unitStems[r % 10] }
        }
        let soft = stem == "трет"
        let ending: String
        switch form {
        case .masculine: ending = soft ? "ій" : "ий"
        case .neuter: ending = soft ? "є" : "е"
        case .feminine: ending = soft ? "я" : "а"
        case .genitive: ending = soft ? "ього" : "ого"
        case .locative: ending = soft ? "ьому" : "ому"
        case .instrumental: ending = soft ? "ім" : "им"
        }
        return (prefix > 0 ? spell(String(prefix)) + " " : "") + stem + ending
    }

    private static let months = "січня|лютого|березня|квітня|травня|червня|липня|серпня|вересня|жовтня|листопада|грудня"
    /// "2027 року" / "у 2027 році" / "2027 рік" / "2027 роком" / "2027 р." (a year: four digits)
    private static let yearWithNoun = try! NSRegularExpression(
        pattern: "(?:(?<!\\p{L})([уУвВ])\\s+)?(?<![\\d\\p{L}])(\\d{4})(?:-(?:го|му|й|ий|м))?\\s+(року|році|рік|роком|р\\.)(?!\\p{L})")
    /// "15 березня", "на 3 травня", "15-го березня"
    private static let dayOfMonth = try! NSRegularExpression(
        pattern: "(?:(?<!\\p{L})(на|по|На|По)\\s+)?(?<![\\d\\p{L}.,])(\\d{1,2})(?:-(?:го|е|те))?(?=\\s+(?:\(months))(?!\\p{L}))",
        options: [.caseInsensitive])
    /// "2-й", "15-го", "у 2027-му"
    private static let suffixed = try! NSRegularExpression(
        pattern: "(?<![\\d\\p{L}.,])(\\d{1,4})-(го|му|ий|й|м|те|е|та|а)(?!\\p{L})")

    /// Dates, years and numbers written with an ordinal ending, in words.
    static func ordinals(_ text: String) -> String {
        var out = replacing(yearWithNoun, in: text) { g, rest in
            guard let y = g[2], let year = Int(y) else { return nil }
            let prep = g[1].map { $0 + " " } ?? ""
            switch g[3]! {
            case "року": return prep + ordinal(year, .genitive) + " року"
            case "році": return prep + ordinal(year, .locative) + " році"
            case "рік": return prep + ordinal(year, .masculine) + " рік"
            case "роком": return prep + ordinal(year, .instrumental) + " роком"
            default:
                // "р.": року, or році after у / в; the full stop kept where it also ends the sentence
                let noun = g[1] == nil ? ordinal(year, .genitive) + " року" : ordinal(year, .locative) + " році"
                let trimmed = rest.drop { $0 == " " }
                let endsSentence = rest.isEmpty || rest.first == "\n" || (rest.first == " " && trimmed.first?.isUppercase == true)
                return prep + noun + (endsSentence ? "." : "")
            }
        }
        out = replacing(suffixed, in: out) { g, _ in
            guard let d = g[1], let n = Int(d) else { return nil }
            let form: Form
            switch g[2]! {
            case "го": form = .genitive
            case "му": form = .locative
            case "м": form = .instrumental
            case "те", "е": form = .neuter
            case "та", "а": form = .feminine
            default: form = .masculine
            }
            return ordinal(n, form)
        }
        out = replacing(dayOfMonth, in: out) { g, _ in
            guard let d = g[2], let day = Int(d), (1...31).contains(day) else { return nil }
            // "на / по 3 травня": its accusative (третє); otherwise when it happens (третього)
            if let prep = g[1] { return prep + " " + ordinal(day, .neuter) }
            return ordinal(day, .genitive)
        }
        return out
    }

    /// Each match replaced by what `make` returns from its groups (nil: left as it is) and the text after it.
    private static func replacing(_ regex: NSRegularExpression, in text: String,
                                  _ make: ([String?], Substring) -> String?) -> String {
        let ns = text as NSString
        var out = ""
        var last = 0
        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let groups = (0..<m.numberOfRanges).map { i -> String? in
                m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i))
            }
            let after = Substring(ns.substring(from: m.range.location + m.range.length))
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            out += make(groups, after) ?? ns.substring(with: m.range)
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
