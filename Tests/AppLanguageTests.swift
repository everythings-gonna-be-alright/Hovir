import Testing
@testable import Hovir

/// A phone set to Russian sees Hovir in Ukrainian (not English, iOS's fallback); a phone that lists Ukrainian or
/// English first keeps its choice.
struct AppLanguageTests {
    @Test func russianFirstGetsUkrainian() {
        #expect(AppLanguage.override(for: ["ru-RU"]) == "uk")
        #expect(AppLanguage.override(for: ["ru", "en-US"]) == "uk")
        #expect(AppLanguage.override(for: ["de-DE", "ru-UA", "en"]) == "uk")
    }

    @Test func ukrainianOrEnglishFirstIsKept() {
        #expect(AppLanguage.override(for: ["uk-UA", "ru-RU"]) == nil)
        #expect(AppLanguage.override(for: ["en-GB", "ru-RU"]) == nil)
        #expect(AppLanguage.override(for: ["de-DE", "fr-FR"]) == nil)
        #expect(AppLanguage.override(for: []) == nil)
    }
}
