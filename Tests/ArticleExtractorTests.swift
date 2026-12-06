import Foundation
import Testing
@testable import Hovir

/// A web page in, the article to read out: its title and paragraphs, without menus, ads, comments or footer.
@MainActor
struct ArticleExtractorTests {
    func page(_ fixture: String) throws -> Page {
        Page(html: try String(contentsOf: Fixture.url(fixture), encoding: .utf8),
             url: URL(string: "https://daily.example.com/news/trees")!)
    }

    @Test func keepsTheArticleAndDropsTheClutter() async throws {
        let article = try await ArticleExtractor().extract(page("article-en.html"))
        #expect(article.title == "City will plant ten thousand trees along the river")
        #expect(article.paragraphs.first?.hasPrefix("The city council approved a new plan") == true)
        #expect(article.paragraphs.contains { $0.hasPrefix("The first two thousand trees") })
        let all = article.paragraphs.joined(separator: " ")
        for clutter in ["SNEAKERS", "First! Great news", "All rights reserved", "Sport"] {
            #expect(!all.contains(clutter), "kept clutter: \(clutter)")
        }
    }

    @Test func knowsTheArticlesLanguage() async throws {
        let uk = try await ArticleExtractor().extract(page("article-uk.html"))
        #expect(uk.lang == "uk")
        #expect(uk.title == "Місто висадить десять тисяч дерев уздовж річки")
        #expect(uk.paragraphs.count == 6)   // not the site's "found a typo? Ctrl + Enter" note
        let en = try await ArticleExtractor().extract(page("article-en.html"))
        #expect(en.lang == "en")
    }

    @Test func pageWithoutAnArticleIsRefused() async throws {
        let login = try page("login.html")
        await #expect(throws: ArticleExtractor.Failure.noArticle) {
            try await ArticleExtractor().extract(login)
        }
    }

    /// Encyclopedia-style pages: the headline without the site's name, no fact tables, no citation marks,
    /// no one-word list fragments; real list items and headings stay.
    @Test func readsProseNotTablesCitationsOrSiteName() async throws {
        let article = try await ArticleExtractor().extract(page("wiki-like.html"))
        #expect(article.title == "Common sunflower")
        let all = article.paragraphs.joined(separator: "\n")
        for junk in ["For other uses", "Conservation status", "Least Concern", "Secure", "Helianthus", "[1]", "[2]", "[3]"] {
            #expect(!all.contains(junk), "read out: \(junk)")
        }
        #expect(!article.paragraphs.contains("Oil"))
        #expect(article.paragraphs.contains("Uses"))
        #expect(article.paragraphs.contains("Seeds are roasted and eaten as a snack across eastern Europe."))
        #expect(article.paragraphs.first?.hasPrefix("The common sunflower is a species") == true)
    }

    /// Any language, not just ours: from the page's lang attribute, or recognised from the text when it has none.
    @Test func knowsOtherLanguagesToo() async throws {
        #expect(try await ArticleExtractor().extract(page("article-de.html")).lang == "de")
        #expect(try await ArticleExtractor().extract(page("article-de-nolang.html")).lang == "de")
    }

    /// Zero-width and joiner characters some sites hide in their text would trip up the voice.
    @Test func invisibleCharactersAreRemoved() async throws {
        let article = try await ArticleExtractor().extract(page("article-de.html"))
        let invisible: Set<Unicode.Scalar> = ["\u{200B}", "\u{200C}", "\u{200D}", "\u{2060}", "\u{FEFF}"]
        #expect(!article.paragraphs.joined().unicodeScalars.contains { invisible.contains($0) })
        #expect(article.paragraphs.joined(separator: " ").contains("weil er die Probleme"))
    }

    /// News-site leftovers: share buttons, ad labels, affiliate notes, the author's bio and contact, "View Bio",
    /// related-article link lists. Only the story itself is read.
    @Test func newsSiteLeftoversAreSkipped() async throws {
        let article = try await ArticleExtractor().extract(page("article-clutter.html"))
        #expect(article.paragraphs.count == 4, "got: \(article.paragraphs)")
        #expect(article.paragraphs.first?.hasPrefix("Sleep tech company") == true)
        #expect(article.paragraphs.last?.hasPrefix("The company raised") == true)
    }

    /// A site's front page is a list of other articles, not something to read out.
    @Test func homePageIsNotAnArticle() async throws {
        let home = Page(html: try String(contentsOf: Fixture.url("article-en.html"), encoding: .utf8),
                        url: URL(string: "https://daily.example.com/")!)
        await #expect(throws: ArticleExtractor.Failure.homePage) {
            try await ArticleExtractor().extract(home)
        }
    }

    /// A page's declared language unless its text plainly says otherwise: many sites' templates declare "en" over
    /// Ukrainian text (and the player then offered the English voice for it).
    @Test func declaredLanguageGivesWayToPlainText() {
        let uk = ["Сьогодні в Києві відбулася зустріч міністрів закордонних справ, на якій обговорили питання безпеки.",
                  "Учасники домовилися продовжити переговори наступного тижня."]
        let en = ["The ministers met in Kyiv today to discuss security and agreed to continue talks next week."]
        #expect(ArticleExtractor.language(declared: "en", text: uk) == "uk")
        #expect(ArticleExtractor.language(declared: "en-US", text: en) == "en")
        #expect(ArticleExtractor.language(declared: "uk", text: uk) == "uk")
        #expect(ArticleExtractor.language(declared: nil, text: en) == "en")
        // too little text to be sure: the declaration stands
        #expect(ArticleExtractor.language(declared: "de", text: ["OK"]) == "de")
    }
}

