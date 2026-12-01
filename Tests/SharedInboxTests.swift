import Foundation
import Testing
@testable import Hovir

/// What the share sheet hands to the app: put by the Share extension, taken once by the app.
struct SharedInboxTests {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("inbox-\(UUID().uuidString)")

    @Test func linkIsTakenOnce() throws {
        let inbox = SharedInbox(directory: dir)
        let url = URL(string: "https://example.com/article")!
        try inbox.put(link: url)
        #expect(inbox.take() == [.link(url)])
        #expect(inbox.take().isEmpty)
    }

    /// The extension's file vanishes when it closes: the inbox keeps its own copy, handed over by take().
    @Test func sharedFileIsCopiedAndHandedOver() throws {
        let inbox = SharedInbox(directory: dir)
        let original = Fixture.url("tone.ogg")
        try inbox.put(file: original)
        let items = inbox.take()
        guard case .file(let copy) = items.first else { Issue.record("expected a file, got \(items)"); return }
        #expect(copy != original)
        #expect(copy.pathExtension == "ogg")
        #expect(try Data(contentsOf: copy) == Data(contentsOf: original))
        #expect(FileManager.default.fileExists(atPath: original.path))
    }

    /// Shared but never opened: an hour later it's stale, not something to pop up; its file is cleaned up.
    @Test func staleItemsExpireAndTheirFilesGo() throws {
        var now = Date()
        let inbox = SharedInbox(directory: dir, now: { now })
        try inbox.put(file: Fixture.url("tone.ogg"))
        now += 2 * 3600
        #expect(inbox.take().isEmpty)
        let left = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".ogg") }
        #expect(left.isEmpty)
    }
}
