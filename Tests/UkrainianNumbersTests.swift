import Foundation
import Testing
@testable import Hovir

/// Digits become Ukrainian words before the voice reads them (HolosTTS has no symbols for digits: "30 листопада"
/// would be read as "листопада"). Cardinal numbers in the nominative; no case agreement yet.
struct UkrainianNumbersTests {
    @Test(arguments: [
        ("0", "нуль"), ("7", "сім"), ("11", "одинадцять"), ("21", "двадцять один"), ("40", "сорок"),
        ("100", "сто"), ("115", "сто п'ятнадцять"), ("999", "дев'ятсот дев'яносто дев'ять"),
        ("1000", "тисяча"), ("2000", "дві тисячі"), ("5000", "п'ять тисяч"), ("21000", "двадцять одна тисяча"),
        ("1000000", "мільйон"), ("2500000", "два мільйони п'ятсот тисяч"), ("2026", "дві тисячі двадцять шість"),
    ])
    func numberInWords(_ digits: String, _ words: String) {
        #expect(UkrainianNumbers.spell(digits) == words)
    }

    @Test func numbersInsideTextAreSpelledOut() {
        #expect(UkrainianNumbers.expand("пошкоджено 13 квартир і 40 вікон")
                == "пошкоджено тринадцять квартир і сорок вікон")
        #expect(UkrainianNumbers.expand("на відстані 1,5 км") == "на відстані один кома п'ять км")
        #expect(UkrainianNumbers.expand("зросла на 3%") == "зросла на три відсотки")
        #expect(UkrainianNumbers.expand("1 500 гривень") == "тисяча п'ятсот гривень")
    }
}
