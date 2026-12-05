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
    /// a voice memo's recording: its file name in Documents/Memos (VoiceMemos)
    var audio: String? = nil

    /// file: an audio file or voice message transcribed in the app (shown with the voice notes);
    /// web: an article saved from Listen & Translate; memo: a voice memo recorded in the app (audio and its text)
    enum Source: String, Codable { case app, keyboard, file, web, memo }

    /// What History shows it as (a voice memo is a voice note with its recording).
    enum Kind: CaseIterable { case voiceNote, keyboard, conversation, article }
    var kind: Kind {
        if session != nil { return .conversation }
        switch source {
        case .keyboard: return .keyboard
        case .web: return .article
        default: return .voiceNote
        }
    }

    /// What its detail screen calls it: a recording kept with a keyboard dictation is both ("Keyboard Recording",
    /// still filed with the keyboard entries); one made in the app is a voice memo; anything else, its kind.
    static func typeName(kind: Kind, hasRecording: Bool) -> String {
        guard hasRecording else { return HistoryView.name(kind) }
        return recordingTitle(fromKeyboard: kind == .keyboard)
    }

    /// The text of a recording with no words heard.
    static func recordingTitle(fromKeyboard: Bool) -> String {
        (fromKeyboard ? "Keyboard Recording" : "Voice Memo").localized
    }

    /// its recording, when it was kept and is still there
    var recording: URL? {
        guard let audio else { return nil }
        let url = VoiceMemos.url(audio)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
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
             session: UUID? = nil, phrases: [SavedPhrase]? = nil, source: Dictation.Source? = nil, url: URL? = nil,
             audio: String? = nil) {
        items.append(Dictation(text: text, date: date, lang: lang, duration: duration, translation: translation,
                               session: session, phrases: phrases, source: source, url: url, audio: audio))
        items.sort { $0.date > $1.date }
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
        save()
    }

    /// Phrases the keyboard dictated on its own (see Bridge.queueHistory). Dropped when history is off.
    func importFromKeyboard() {
        let queued = Bridge.takeQueuedHistory()
        let wav = { (name: String) in Bridge.keyboardAudioDir.appendingPathComponent(name) }
        guard !queued.isEmpty, UserDefaults.standard.object(forKey: "saveHistory") as? Bool ?? true,
              Bridge.keyboardHistory else {
            for q in queued { if let a = q.audio { try? FileManager.default.removeItem(at: wav(a)) } }
            return
        }
        for q in queued {
            // its recording (Keep Recordings › Main Screen and Keyboard), from the App Group into Memos as AAC
            let audio = q.audio.flatMap { VoiceMemos.importWAV(wav($0)) }
            // a recording with no words heard: called a voice memo (nothing at all: skipped)
            if q.text.isEmpty && audio == nil { continue }
            let text = q.text.isEmpty ? Dictation.recordingTitle(fromKeyboard: true) : q.text
            items.append(Dictation(text: text, date: q.date, lang: q.lang, duration: q.duration, translation: q.translation,
                                   source: .keyboard, audio: audio))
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
        if let audio = item.audio { VoiceMemos.delete(audio) }  // a memo's recording goes with it
        save()
    }

    /// A voice memo's text and language once it's transcribed.
    func setTranscript(_ id: UUID, text: String, lang: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].text = text
        items[i].lang = lang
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
        VoiceMemos.deleteAll()
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtection])
    }
}
