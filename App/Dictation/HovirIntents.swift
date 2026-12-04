import AppIntents
import UIKit

// Siri and Shortcuts: dictate, translate a conversation with someone in another language, and read a page or
// text aloud. Each opens Hovir (the mic and the player are in the app) and does the rest by itself.

extension Notification.Name {
    /// a shortcut wants the Dictate tab in front (RootView)
    static let hovirShowDictate = Notification.Name("hovirShowDictate")
}

/// A shortcut couldn't do it: said by Siri / shown by Shortcuts.
struct HovirIntentError: Error, CustomLocalizedStringResourceConvertible {
    let localizedStringResource: LocalizedStringResource
}

/// The languages Hovir speaks, as a shortcut's choice ("Translate into Spanish").
enum HovirLanguage: String, AppEnum {
    case english = "en", ukrainian = "uk", spanish = "es", italian = "it", portuguese = "pt", french = "fr", german = "de"

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Language")
    static let caseDisplayRepresentations: [HovirLanguage: DisplayRepresentation] = [
        .english: "English", .ukrainian: "Ukrainian", .spanish: "Spanish", .italian: "Italian",
        .portuguese: "Portuguese", .french: "French", .german: "German",
    ]
}

/// "Dictate with Hovir": Hovir in front, listening.
struct DictateIntent: AppIntent {
    static let title: LocalizedStringResource = "Dictate with Hovir"
    static let description = IntentDescription("Opens Hovir and starts listening.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        let service = DictationService.shared
        service.translatePair = ""
        NotificationCenter.default.post(name: .hovirShowDictate, object: nil)
        if service.state == .off || service.state == .idle { service.toggleListening() }
        return .result()
    }
}

/// "Translate into Spanish with Hovir": a conversation between your language and theirs, listening.
struct TranslateIntent: AppIntent {
    static let title: LocalizedStringResource = "Translate with Hovir"
    static let description = IntentDescription("Opens Hovir and translates a conversation between your language and theirs, phrase by phrase.")
    static let openAppWhenRun = true

    @Parameter(title: "Their Language")
    var language: HovirLanguage

    static var parameterSummary: some ParameterSummary { Summary("Translate into \(\.$language)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let pair = Self.pair(with: language.rawValue) else {
            throw HovirIntentError(localizedStringResource: "Download this language in Hovir first: touch and hold Translate.")
        }
        let service = DictationService.shared
        service.translatePair = pair
        NotificationCenter.default.post(name: .hovirShowDictate, object: nil)
        if service.state == .off || service.state == .idle { service.toggleListening() }
        return .result()
    }

    /// The pair of `theirs` with your language: the app's (interface) language, else Ukrainian, else English;
    /// only a pair this iPhone can translate now (its languages downloaded).
    static func pair(with theirs: String, interface: String = Bundle.main.preferredLocalizations.first ?? "en",
                     available: [String] = Bridge.translatePairs.map(\.id)) -> String? {
        for mine in [String(interface.prefix(2)), "uk", "en"] where mine != theirs {
            if let id = available.first(where: { Set(Bridge.pairLangs($0)) == [mine, theirs] }) { return id }
        }
        return nil
    }
}

/// "Read with Hovir": a web page or text read aloud in the player. From Shortcuts with a link or text (e.g.
/// Safari's share sheet › Read with Hovir); by voice, what's on the clipboard.
struct ReadIntent: AppIntent {
    static let title: LocalizedStringResource = "Read with Hovir"
    static let description = IntentDescription("Reads a web page or text aloud. With nothing given, reads what's on the clipboard.")
    static let openAppWhenRun = true

    @Parameter(title: "Page or Text")
    var input: String?

    static var parameterSummary: some ParameterSummary { Summary("Read \(\.$input)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let given = input?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let clip = given.isEmpty ? (UIPasteboard.general.url?.absoluteString ?? UIPasteboard.general.string ?? "") : given
        guard let source = Self.source(clip) else {
            throw HovirIntentError(localizedStringResource: "Nothing to read: copy a link or text first.")
        }
        NowPlaying.shared.open(source)
        return .result()
    }

    /// A web link (http/https, nothing else around it) is read as a page; anything else as text.
    static func source(_ s: String) -> ListeningQueue.Source? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if !t.contains(where: \.isWhitespace), let url = URL(string: t), ["http", "https"].contains(url.scheme?.lowercased()) {
            return .page(url)
        }
        return .text(t)
    }
}
