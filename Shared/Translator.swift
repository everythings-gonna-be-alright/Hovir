import Foundation
import Translation

/// On-device translation (Apple's Translation framework), used by the app and the keyboard alike.
/// Only installed language packs are used, so it works offline and in the keyboard; the app downloads
/// the packs once (`LiveTranslation.prepare`). iOS 26+: before it, translation is simply unavailable.
@MainActor
final class Translator {
    static let shared = Translator()
    private var sessions: [String: AnyObject] = [:]

    static var isAvailable: Bool { if #available(iOS 26, *) { true } else { false } }

    /// from/to: tinyasr / Bridge codes ("uk", "en"). Same language: the text unchanged.
    func translate(_ text: String, from: String, to: String) async throws -> String {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, from != to else { return text }
        guard #available(iOS 26, *) else { throw Failure.unavailable }
        let key = "\(from)>\(to)"
        // kept only once it has translated: a session made before the packs were installed stays broken
        // (until the app restarts), so a failed one is never reused
        let session = (sessions[key] as? TranslationSession) ?? TranslationSession(
            installedSource: Locale.Language(identifier: from), target: Locale.Language(identifier: to))
        do {
            let out = try await session.translate(text).targetText
            sessions[key] = session
            return out
        } catch {
            sessions[key] = nil
            throw error
        }
    }

    /// Language packs were just installed: sessions made before can't see them, start fresh ones.
    func reset() { sessions = [:] }

    enum Failure: LocalizedError {
        case unavailable
        var errorDescription: String? { "Translation needs iOS 26 or later.".localized }
    }
}
