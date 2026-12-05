import Foundation
import Testing
@testable import Hovir

/// Deleting from History asks nothing: the entries go at once and an Undo bar brings them back. A voice memo's
/// recording is kept until the deletion can no longer be undone.
@MainActor
struct HistoryUndoTests {
    private final class Deleted { var names: [String] = [] }

    private func store(_ deleted: Deleted) -> HistoryStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("history-\(UUID().uuidString).json")
        let s = HistoryStore(url: url, importKeyboard: false) { deleted.names.append($0) }
        s.add("first", lang: "uk", duration: 1, date: Date(timeIntervalSince1970: 1_800_000_000))
        s.add("memo", lang: "uk", duration: 5, date: Date(timeIntervalSince1970: 1_800_000_100), source: .memo, audio: "m.m4a")
        s.add("last", lang: "uk", duration: 1, date: Date(timeIntervalSince1970: 1_800_000_200))
        return s
    }

    @Test func removedAtOnceRecordingKept() {
        let deleted = Deleted(), s = store(deleted)
        let memo = s.items[1]
        s.remove([memo.id])
        #expect(s.items.map(\.text) == ["last", "first"])
        #expect(s.removed.map(\.id) == [memo.id])
        #expect(deleted.names.isEmpty)
    }

    @Test func undoPutsThemBackInPlace() {
        let deleted = Deleted(), s = store(deleted)
        s.remove([s.items[0].id, s.items[1].id])
        s.undoRemoval()
        #expect(s.items.map(\.text) == ["last", "memo", "first"])
        #expect(s.removed.isEmpty)
        #expect(deleted.names.isEmpty)
    }

    @Test func finishingDeletesTheRecording() {
        let deleted = Deleted(), s = store(deleted)
        s.remove([s.items[1].id])
        s.finishRemoval()
        #expect(deleted.names == ["m.m4a"])
        #expect(s.removed.isEmpty)
        s.undoRemoval()   // too late: nothing comes back
        #expect(s.items.count == 2)
    }

    /// A second deletion finishes the first: only the latest can be undone.
    @Test func aNewDeletionFinishesThePrevious() {
        let deleted = Deleted(), s = store(deleted)
        s.remove([s.items[1].id])
        s.remove([s.items[0].id])
        #expect(deleted.names == ["m.m4a"])
        s.undoRemoval()
        #expect(s.items.map(\.text) == ["last", "first"])
    }

    /// Kept on disk: a store reopened on the same file doesn't see what was removed.
    @Test func removalIsSaved() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("history-\(UUID().uuidString).json")
        let s = HistoryStore(url: url, importKeyboard: false) { _ in }
        s.add("a", lang: "uk", duration: 1)
        s.add("b", lang: "uk", duration: 1)
        s.remove([s.items[0].id])
        #expect(HistoryStore(url: url, importKeyboard: false) { _ in }.items.count == 1)
    }
}
