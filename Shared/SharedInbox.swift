import Foundation

/// What the share sheet hands to the app. The Share extension puts a link or a copy of a file here (in the
/// App Group); the app takes everything once when it comes forward. One JSON list plus the copied files.
struct SharedInbox {
    enum Item: Equatable {
        /// a web page to listen to
        case link(URL)
        /// an audio or video file to transcribe; after take() it belongs to the caller (delete it when done)
        case file(URL)
        /// a fragment of text selected in another app, to listen to
        case text(String)
    }

    /// The App Group's inbox, shared by the app and its Share extension (the group id is spelled out here so
    /// the extension needs only this file).
    static var shared: SharedInbox? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.mju5bgnrys.hovir")
            .map { SharedInbox(directory: $0.appendingPathComponent("Inbox", isDirectory: true)) }
    }

    /// The app's URL for "something is waiting in the inbox" (the Share extension opens it).
    static let openURL = URL(string: "hovir://inbox")!

    let directory: URL
    /// shared longer ago than this and never opened: dropped
    static let lifetime: TimeInterval = 3600
    private let now: () -> Date

    init(directory: URL, now: @escaping () -> Date = Date.init) {
        self.directory = directory
        self.now = now
    }

    private var listURL: URL { directory.appendingPathComponent("inbox.json") }

    private struct Entry: Codable {
        var link: URL?
        /// a file name inside `directory`
        var file: String?
        var text: String?
        var date = Date()
    }

    func put(link: URL) throws {
        try append(Entry(link: link, date: now()))
    }

    func put(text: String) throws {
        try append(Entry(text: text, date: now()))
    }

    /// Copies the file in: the extension's own copy disappears when the share sheet closes.
    func put(file: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = UUID().uuidString + (file.pathExtension.isEmpty ? "" : "." + file.pathExtension)
        try FileManager.default.copyItem(at: file, to: directory.appendingPathComponent(name))
        try append(Entry(file: name, date: now()))
    }

    /// Everything waiting, oldest first; the inbox is empty afterwards.
    func take() -> [Item] {
        let entries = load()
        try? FileManager.default.removeItem(at: listURL)
        let cutoff = now().addingTimeInterval(-Self.lifetime)
        for e in entries where e.date < cutoff {
            if let name = e.file { try? FileManager.default.removeItem(at: directory.appendingPathComponent(name)) }
        }
        return entries.filter { $0.date >= cutoff }.compactMap { e in
            if let link = e.link { return .link(link) }
            if let name = e.file { return .file(directory.appendingPathComponent(name)) }
            if let text = e.text { return .text(text) }
            return nil
        }
    }

    private func append(_ entry: Entry) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(load() + [entry]).write(to: listURL, options: .atomic)
    }

    private func load() -> [Entry] {
        guard let data = try? Data(contentsOf: listURL) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }
}
