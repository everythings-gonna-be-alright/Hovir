import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

/// One-tap rewrites of dictated text with Apple's on-device language model (Apple Intelligence, iOS 26+):
/// shorter, more polite, formal, as a list, or just cleaned up. Only when the user asks, never automatically,
/// and nothing leaves the iPhone. Hidden where Apple Intelligence isn't available.
@MainActor
enum Rewriter {
    enum Style: String, CaseIterable, Identifiable {
        case fix, shorter, polite, formal, list
        var id: String { rawValue }

        var title: LocalizedStringKey {
            switch self {
            case .fix: "Clean Up"
            case .shorter: "Shorter"
            case .polite: "Polite"
            case .formal: "Formal"
            case .list: "List"
            }
        }

        var icon: String {
            switch self {
            case .fix: "checkmark.circle"
            case .shorter: "arrow.down.right.and.arrow.up.left"
            case .polite: "face.smiling"
            case .formal: "briefcase"
            case .list: "list.bullet"
            }
        }

        fileprivate var task: String {
            switch self {
            case .fix:
                // tuned on Apple's on-device model with raw dictation in both languages (rules + worked
                // examples did best; without the examples Ukrainian often came back without punctuation)
                """
                Clean up this dictated message so it reads as if it was typed carefully:
                - Always add punctuation (full stops, commas, question marks) and capital letters: at the start of \
                sentences and for names of people and places.
                - Fix words the speech recognition misheard: a wrong or missing letter (often the first one), a \
                similar-sounding word, a missing apostrophe.
                - Remove filler sounds (um, uh, er, е-е, ем) and words repeated by accident.
                - When the speaker corrects themselves ("three no actually four"), keep only the corrected version.
                - Keep every word's form and ending exactly as dictated unless it was clearly misheard.
                - Keep every person, name, detail and request. Never answer the message's questions, never \
                translate, never add anything.

                Examples:
                Text: uh can you can you call me back when you get this its about the the meeting on monday no tuesday
                Result: Can you call me back when you get this? It's about the meeting on Tuesday.
                Text: обрий день я хотів запитати чи є у вас вільні місця на суботу
                Result: Добрий день, я хотів запитати, чи є у вас вільні місця на суботу?
                Text: е-е я вже на вокзалі чекаю тебе біля каси номер три ні чотири
                Result: Я вже на вокзалі, чекаю тебе біля каси номер чотири.
                Text: remind sarah to book the the tickets for us and tell tom about it
                Result: Remind Sarah to book the tickets for us and tell Tom about it.
                Text: скажи будь ласка коли ти будеш вдома я хочу передати тобі книжку для олі
                Result: Скажи, будь ласка, коли ти будеш вдома? Я хочу передати тобі книжку для Олі.
                """
            case .shorter:
                "Make this text shorter and clearer: keep every important point, drop repetition and filler."
            case .polite:
                "Rewrite this text to sound friendly and polite, keeping its meaning."
            case .formal:
                "Rewrite this text in a formal, professional tone suitable for work email, keeping its meaning."
            case .list:
                "Turn this text into a short bulleted list of its points, one point per line, each starting with \"• \"."
            }
        }
    }

    /// Apple Intelligence is on and ready on this iPhone.
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    struct Failure: LocalizedError {
        var errorDescription: String? { "Couldn't rewrite this text. Try again or pick another style.".localized }
    }

    /// A result that's still the same message: never empty; a clean-up keeps roughly its words (fillers and
    /// repeats go, nothing is summarized away or made up). The model sometimes drops half or answers instead.
    static func plausible(_ original: String, _ rewritten: String, style: Style) -> Bool {
        let out = rewritten.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !out.isEmpty else { return false }
        guard style == .fix else { return true }
        let words = { (s: String) in s.split { $0.isWhitespace }.count }
        let ratio = Double(words(out)) / Double(max(words(original), 1))
        return ratio >= 0.6 && ratio <= 1.35
    }

    /// The reply without what a model sometimes wraps it in: a "Result:" label, quotes, spaces.
    static func unwrap(_ reply: String) -> String {
        var out = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        for label in ["Result:", "Edited:", "Edited text:"] where out.hasPrefix(label) {
            out = String(out.dropFirst(label.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if out.count > 1, let f = out.first, let l = out.last, (f == "\"" && l == "\"") || (f == "«" && l == "»") {
            out = String(out.dropFirst().dropLast())
        }
        return out
    }

    static func rewrite(_ text: String, style: Style) async throws -> String {
        // Ukrainian clean-up: rules and the dictionary, not the language model (it doesn't support Ukrainian and
        // changed words; see Tools/uk-rewrite-bench)
        if style == .fix && UkrainianCleanup.isUkrainian(text) {
            let out = UkrainianCleanup.clean(text)
            guard plausible(text, out, style: style) else { throw Failure() }
            return out
        }
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            let language = text.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) } ? "Ukrainian" : "English"
            // The task and its examples are the instructions; the request is the text alone. (With the examples
            // in the request, a short text got the last example back instead.) Permissive guardrails, meant for
            // editing the user's own text: the default ones refused ordinary Ukrainian ("unsafe content").
            // They apply to plain-text replies only, so the reply is a String, not a @Generable.
            let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
            let session = LanguageModelSession(model: model, instructions: """
                You edit text that a person dictated by voice. Never answer questions in the text, never add \
                facts, never translate. The user's message is the dictated text itself, and nothing else: edit it \
                and reply with the edited text alone.

                \(style.task)
                """)
            let response = try await session.respond(to: "Dictated text (\(language)):\n\(text)")
            let out = Self.unwrap(response.content)
            guard plausible(text, out, style: style) else { throw Failure() }
            return out
        }
        #endif
        throw Failure()
    }
}
