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
        let session = (sessions[key] as? TranslationSession) ?? TranslationSession(
            installedSource: Locale.Language(identifier: from), target: Locale.Language(identifier: to))
        sessions[key] = session
        do {
            return try await session.translate(text).targetText
        } catch {
            sessions[key] = nil  // a session made before the packs were installed stays broken
            throw error
        }
    }

    enum Failure: LocalizedError {
        case unavailable
        var errorDescription: String? { "Translation needs iOS 26 or later.".localized }
    }
}
