import Foundation

struct Dictation: Identifiable, Codable, Hashable {
    var id = UUID()
    var text: String
    var date: Date
    var lang: String
    var duration: TimeInterval
    var translation: String? = nil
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

    func add(_ text: String, lang: String, duration: TimeInterval, translation: String? = nil, date: Date = Date()) {
        items.append(Dictation(text: text, date: date, lang: lang, duration: duration, translation: translation))
        items.sort { $0.date > $1.date }
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
        save()
    }

    /// Phrases the keyboard dictated on its own (see Bridge.queueHistory). Dropped when history is off.
    func importFromKeyboard() {
        let queued = Bridge.takeQueuedHistory()
        guard !queued.isEmpty, UserDefaults.standard.object(forKey: "saveHistory") as? Bool ?? true else { return }
        for q in queued {
            items.append(Dictation(text: q.text, date: q.date, lang: q.lang, duration: q.duration, translation: q.translation))
        }
        items.sort { $0.date > $1.date }
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
        save()
    }

    func delete(_ item: Dictation) {
        items.removeAll { $0.id == item.id }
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
