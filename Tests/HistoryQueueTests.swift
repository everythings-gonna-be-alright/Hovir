import Foundation
import Testing
@testable import Hovir

/// The keyboard's dictations wait in the App Group until the app files them in History. Two keyboard extensions
/// (EN and UK) add, the app collects. Before, all of them shared one JSON file: the keyboard read, appended and wrote
/// it back, the app read and deleted it, so an entry added in between was lost. Now each entry is its own file.
struct HistoryQueueTests {
    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("hq-\(UUID().uuidString)", isDirectory: true)
    }

    private func entry(_ text: String, _ seconds: TimeInterval = 0) -> QueuedDictation {
        QueuedDictation(text: text, translation: nil, lang: "uk", date: Date(timeIntervalSince1970: 1_800_000_000 + seconds),
                        duration: 2)
    }

    @Test func addedThenCollectedOnceInOrder() throws {
        let q = HistoryQueue(dir: folder())
        try q.add(entry("друге", 2))
        try q.add(entry("перше", 1))
        #expect(q.take().map(\.text) == ["перше", "друге"])
        #expect(q.take().isEmpty)
    }

    @Test func emptyOrMissingFolderIsNothing() {
        #expect(HistoryQueue(dir: folder()).take().isEmpty)
    }

    /// Keyboards adding while the app collects, over and over: every entry arrives exactly once.
    @Test func nothingLostWhileAddingAndCollecting() async throws {
        let q = HistoryQueue(dir: folder())
        let collected = await withTaskGroup(of: [String].self) { group in
            for k in 0..<2 {   // the two keyboards
                group.addTask {
                    for i in 0..<200 { try? q.add(entry("kb\(k)-\(i)", Double(i))) }
                    return []
                }
            }
            group.addTask {   // the app, collecting meanwhile
                var got: [String] = []
                for _ in 0..<300 { got += q.take().map(\.text) }
                return got
            }
            var all: [String] = []
            for await part in group { all += part }
            return all
        }
        let all = collected + q.take().map(\.text)
        #expect(all.count == 400)
        #expect(Set(all).count == 400)
    }

    /// A file that isn't an entry (a half-written one from an older build, junk) doesn't block the rest, and goes.
    @Test func aBrokenFileIsSkippedAndRemoved() throws {
        let dir = folder()
        let q = HistoryQueue(dir: dir)
        try q.add(entry("добре"))
        try Data("{".utf8).write(to: dir.appendingPathComponent("broken.json"))
        #expect(q.take().map(\.text) == ["добре"])
        #expect((try? FileManager.default.contentsOfDirectory(atPath: dir.path))?.isEmpty == true)
    }

    /// Entries an older keyboard left in the old single file are collected too, once.
    @Test func theOldSingleFileIsCollected() throws {
        let dir = folder(), legacy = folder().appendingPathExtension("json")
        try JSONEncoder().encode([entry("старе", 1)]).write(to: legacy)
        let q = HistoryQueue(dir: dir, legacy: legacy)
        try q.add(entry("нове", 2))
        #expect(q.take().map(\.text) == ["старе", "нове"])
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
    }
}
