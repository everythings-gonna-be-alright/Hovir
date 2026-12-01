import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Second pass over every finished phrase: Apple's on-device language model (Foundation Models, Apple
/// Intelligence, iOS 26+), a different model from the recognizer, fixes misheard words, spelling, grammar and
/// punctuation. Still nothing leaves the iPhone. Any doubt about the answer (an error, a refusal, a reply
/// that looks rewritten rather than corrected) keeps the recognizer's text.
@MainActor
final class Proofreader: ObservableObject {
    static let shared = Proofreader()

    /// experimental: off unless turned on in Settings › Dictation
    @AppStorage("proofread") var enabled = false

    /// Why it can't run on this iPhone, nil when it can (shown in Settings).
    var unavailableReason: String? {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return nil
            case .unavailable(.appleIntelligenceNotEnabled): return "Turn on Apple Intelligence in Settings to use it.".localized
            case .unavailable(.modelNotReady): return "Apple Intelligence is still downloading its model.".localized
            case .unavailable(.deviceNotEligible): return "This iPhone doesn't support Apple Intelligence.".localized
            case .unavailable: return "Apple Intelligence isn't available.".localized
            }
        }
        #endif
        return "Needs iOS 26 or later.".localized
    }

    /// The corrected text, or `text` unchanged. lang: "uk" / "en".
    func fix(_ text: String, lang: String) async -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard enabled, text.count > 2, text.contains(where: \.isLetter) else { return text }
        #if canImport(FoundationModels)
        if #available(iOS 26, *), SystemLanguageModel.default.isAvailable {
            if let fixed = await Self.correct(text, lang: lang), Self.plausible(fixed, for: text) { return fixed }
        }
        #endif
        return text
    }

    /// Warms the model up while the user is still speaking, so the first phrase isn't kept waiting.
    func prewarm() {
        #if canImport(FoundationModels)
        if #available(iOS 26, *), enabled, SystemLanguageModel.default.isAvailable {
            Self.session().prewarm()
        }
        #endif
    }

    /// A correction keeps the script and roughly the length; anything else is a rewrite or a chat reply.
    private static func plausible(_ fixed: String, for original: String) -> Bool {
        guard !fixed.isEmpty else { return false }
        let ratio = Double(fixed.count) / Double(original.count)
        guard ratio > 0.6, ratio < 1.5 else { return false }
        return isCyrillic(fixed) == isCyrillic(original)
    }

    private static func isCyrillic(_ s: String) -> Bool {
        s.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) }
    }

    #if canImport(FoundationModels)
    @available(iOS 26, *)
    private static func session() -> LanguageModelSession {
        LanguageModelSession(instructions: """
            You proofread text produced by speech recognition. Fix misrecognized words (words that sound alike \
            but make no sense in context), spelling, grammar, punctuation and capitalization. Keep the same \
            language: never translate. Keep the meaning and the speaker's wording; do not add, remove, \
            summarize or answer anything. If the text is already correct, return it unchanged.
            """)
    }

    @available(iOS 26, *)
    private static func correct(_ text: String, lang: String) async -> String? {
        let language = lang == "uk" ? "Ukrainian" : lang == "en" ? "English" : lang
        do {
            // a fresh session per phrase: one phrase's text never steers the next
            let response = try await session().respond(
                to: "Language: \(language)\nText: \(text)",
                generating: Correction.self,
                options: GenerationOptions(samplingMode: .greedy))
            return response.content.text.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            #if DEBUG
            NSLog("Hovir proofread: %@", String(describing: error))
            #endif
            return nil
        }
    }
    #endif
}

#if canImport(FoundationModels)
@available(iOS 26, *)
@Generable
struct Correction {
    @Guide(description: "The corrected text, in the same language as the input")
    var text: String
}
#endif
