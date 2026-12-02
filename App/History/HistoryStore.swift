import Foundation

struct Dictation: Identifiable, Codable, Hashable {
    var id = UUID()
    var text: String
    var date: Date
    var lang: String
    var duration: TimeInterval
    var translation: String? = nil
    /// The translation conversation this utterance belongs to (from turning translation on until Clear);
    /// History shows a conversation as one entry. nil: a plain dictation.
    var session: UUID? = nil
    /// The utterance's phrases with their translations, for showing a conversation as bubbles.
    var phrases: [SavedPhrase]? = nil
    /// Dictated in the app (a voice note) or through the keyboard; nil in entries saved before this existed.
    var source: Source? = nil
    /// a web page saved from Listen & Translate: where it came from (to listen again)
    var url: URL? = nil

    /// file: an audio file or voice message transcribed in the app (shown with the voice notes);
    /// web: an article saved from Listen & Translate
    enum Source: String, Codable { case app, keyboard, file, web }

    /// What History shows it as.
    enum Kind: CaseIterable { case voiceNote, keyboard, conversation, article }
    var kind: Kind {
        if session != nil { return .conversation }
        switch source {
        case .keyboard: return .keyboard
        case .web: return .article
        default: return .voiceNote
        }
    }
}

/// One phrase of a saved conversation (same id as the on-screen Phrase, so removing it there removes it here).
struct SavedPhrase: Identifiable, Codable, Hashable {
    var id: UUID
    var text: String
    var lang: String
    var translation: String?
    var target: String?

    /// As a finished on-screen phrase, to draw with PhraseBubble.
    var phrase: Phrase {
        var p = Phrase(utterance: 0, raw: text, text: text, lang: lang)
        p.closed = true; p.translation = translation; p.target = target; p.translated = true; p.done = true
        return p
    }
}

/// Past dictations, newest first, as JSON in the app's Documents (never in the App Group:
/// the keyboard has no business reading history).
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()
    static let limit = 500

    @Published private(set) var items: [Dictation] = []

    private let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("history.json")

    private init() {
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([Dictation].self, from: data) {
            items = saved
        }
        importFromKeyboard()
    }

    func add(_ text: String, lang: String, duration: TimeInterval, translation: String? = nil, date: Date = Date(),
             session: UUID? = nil, phrases: [SavedPhrase]? = nil, source: Dictation.Source? = nil, url: URL? = nil) {
        items.append(Dictation(text: text, date: date, lang: lang, duration: duration, translation: translation,
                               session: session, phrases: phrases, source: source, url: url))
        items.sort { $0.date > $1.date }
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
        save()
    }

    /// Phrases the keyboard dictated on its own (see Bridge.queueHistory). Dropped when history is off.
    func importFromKeyboard() {
        let queued = Bridge.takeQueuedHistory()
        guard !queued.isEmpty, UserDefaults.standard.object(forKey: "saveHistory") as? Bool ?? true,
              Bridge.keyboardHistory else { return }
        for q in queued {
            items.append(Dictation(text: q.text, date: q.date, lang: q.lang, duration: q.duration, translation: q.translation,
                                   source: .keyboard))
        }
        items.sort { $0.date > $1.date }
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
        save()
    }

    /// The text edited by hand (History › Edit). Its translation, if any, stays as it was.
    func update(_ item: Dictation, text: String) {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[i].text = text
        save()
    }

    func delete(_ item: Dictation) {
        items.removeAll { $0.id == item.id }
        save()
    }

    /// Removes one phrase from the conversation it was saved in (an utterance left empty goes too).
    func removePhrase(_ id: UUID) {
        var changed = false
        for i in items.indices.reversed() where items[i].phrases?.contains(where: { $0.id == id }) == true {
            items[i].phrases?.removeAll { $0.id == id }
            let rest = items[i].phrases ?? []
            if rest.isEmpty {
                items.remove(at: i)
            } else {
                items[i].text = rest.map(\.text).joined(separator: " ")
                let t = rest.compactMap(\.translation)
                items[i].translation = t.isEmpty ? nil : t.joined(separator: " ")
            }
            changed = true
        }
        if changed { save() }
    }

    func deleteSession(_ session: UUID) {
        items.removeAll { $0.session == session }
        save()
    }

    func clear() {
        items = []
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtection])
    }
}
