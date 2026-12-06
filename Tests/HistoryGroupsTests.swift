import Foundation
import Testing
@testable import Hovir

/// History's own groups: named, coloured, an entry in any number of them; kept in their own file.
struct HistoryGroupsTests {
    private func store(_ url: URL = FileManager.default.temporaryDirectory
        .appendingPathComponent("groups-\(UUID().uuidString).json")) -> (HistoryGroups, URL) {
        (HistoryGroups(url: url), url)
    }

    @Test func createsWithTrimmedName() {
        let (g, _) = store()
        let made = g.create(name: "  Work ", color: .green)
        #expect(made?.name == "Work")
        #expect(g.groups.map(\.name) == ["Work"])
        #expect(g.create(name: "   ", color: .blue) == nil)  // no name, no group
        #expect(g.groups.count == 1)
    }

    @Test func entryInSeveralGroups() {
        let (g, _) = store()
        let work = g.create(name: "Work", color: .blue)!, ideas = g.create(name: "Ideas", color: .amber)!
        let e = UUID()
        g.add([e], to: work.id)
        g.add([e], to: ideas.id)
        g.add([e], to: work.id)  // twice: still once
        #expect(g.groups(of: e).map(\.id) == [work.id, ideas.id])
        #expect(g.group(work.id)?.members == [e])
    }

    @Test func toggleAndRemove() {
        let (g, _) = store()
        let work = g.create(name: "Work", color: .blue)!
        let a = UUID(), b = UUID()
        g.add([a, b], to: work.id)
        g.toggle(a, in: work.id)
        #expect(g.group(work.id)?.members == [b])
        g.toggle(a, in: work.id)
        #expect(g.contains(a, in: work.id))
        g.remove([a, b], from: work.id)
        #expect(g.group(work.id)?.members.isEmpty == true)
    }

    /// Renaming or recolouring keeps the entries; deleting a group never deletes them from History.
    @Test func renameAndDelete() {
        let (g, _) = store()
        let work = g.create(name: "Work", color: .blue)!
        let e = UUID()
        g.add([e], to: work.id)
        g.update(work.id, name: "Job", color: .pink)
        #expect(g.group(work.id)?.name == "Job")
        #expect(g.group(work.id)?.color == .pink)
        #expect(g.group(work.id)?.members == [e])
        g.update(work.id, name: " ", color: .pink)  // an empty name keeps the old one
        #expect(g.group(work.id)?.name == "Job")
        g.delete(work.id)
        #expect(g.groups.isEmpty)
        #expect(g.groups(of: e).isEmpty)
    }

    @Test func keptBetweenLaunches() {
        let (g, url) = store()
        let work = g.create(name: "Work", color: .teal)!
        let e = UUID()
        g.add([e], to: work.id)
        let again = HistoryGroups(url: url)
        #expect(again.groups.map(\.name) == ["Work"])
        #expect(again.group(work.id)?.color == .teal)
        #expect(again.contains(e, in: work.id))
    }

    /// Entries gone from History are let go of; the group stays even when nothing is left in it.
    @Test func prunesEntriesNoLongerInHistory() {
        let (g, _) = store()
        let work = g.create(name: "Work", color: .blue)!
        let kept = UUID(), gone = UUID()
        g.add([kept, gone], to: work.id)
        g.prune(keeping: [kept])
        #expect(g.group(work.id)?.members == [kept])
        g.prune(keeping: [])
        #expect(g.groups.count == 1)
    }

    /// Dragged onto another group's chip: it takes that group's place (the others shift), and stays there.
    @Test func movesGroupToAnotherPlace() {
        let (g, url) = store()
        let a = g.create(name: "A", color: .blue)!, b = g.create(name: "B", color: .green)!, c = g.create(name: "C", color: .pink)!
        g.move(c.id, to: a.id)
        #expect(g.groups.map(\.name) == ["C", "A", "B"])
        g.move(c.id, to: b.id)
        #expect(g.groups.map(\.name) == ["A", "B", "C"])
        g.move(a.id, to: a.id)
        #expect(g.groups.map(\.name) == ["A", "B", "C"])
        #expect(HistoryGroups(url: url).groups.map(\.name) == ["A", "B", "C"])
        _ = b
    }
}
