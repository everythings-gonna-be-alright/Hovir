import Foundation

/// The keyboard's dictations until the app files them in History (History lives in the app's own Documents). Two
/// keyboard extensions (EN and UK) add, the app collects: each entry is its own file, written under a temporary name
/// and renamed into place, so no file is ever rewritten by two processes and the app never reads half of one. (One
/// shared JSON file, read-appended-rewritten by the keyboards and read-then-deleted by the app, lost an entry added
/// between the app's read and its delete.)
struct HistoryQueue: Sendable {
    let dir: URL
    /// the old single file (history-queue.json), collected once if an older keyboard left entries in it
    var legacy: URL? = nil

    /// Keyboard side.
    func add(_ item: QueuedDictation) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = UUID().uuidString
        let tmp = dir.appendingPathComponent(".\(name).tmp"), final = dir.appendingPathComponent("\(name).json")
        try JSONEncoder().encode(item).write(to: tmp)
        try FileManager.default.moveItem(at: tmp, to: final)
    }

    /// App side: every entry waiting, oldest first, each removed as it's read. A file that isn't an entry goes too.
    func take() -> [QueuedDictation] {
        var items: [QueuedDictation] = []
        if let legacy, let data = try? Data(contentsOf: legacy) {
            try? FileManager.default.removeItem(at: legacy)
            items += (try? JSONDecoder().decode([QueuedDictation].self, from: data)) ?? []
        }
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "json" {
            let data = try? Data(contentsOf: file)
            try? FileManager.default.removeItem(at: file)
            if let item = data.flatMap({ try? JSONDecoder().decode(QueuedDictation.self, from: $0) }) { items.append(item) }
        }
        return items.sorted { $0.date < $1.date }
    }
}
