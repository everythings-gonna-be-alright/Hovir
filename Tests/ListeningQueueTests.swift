import Foundation
import Testing
@testable import Hovir

/// The listening queue: a list that keeps what's added (played items too) until it's removed by hand; one item
/// of it is playing, and what follows it is Up Next. Kept across launches.
@MainActor
struct ListeningQueueTests {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("queue-\(UUID().uuidString).json")
    let page1 = ListeningQueue.Source.page(URL(string: "https://example.com/one")!)
    let page2 = ListeningQueue.Source.page(URL(string: "https://example.com/two")!)
    let text = ListeningQueue.Source.text("Перший абзац.\nДругий абзац.")

    /// Nothing playing: what's shared plays at once. Something playing: it waits its turn, not interrupting.
    @Test func addPlaysWhenIdleAndQueuesOtherwise() {
        let q = ListeningQueue(file: file)
        #expect(q.add(page1) == .playing)
        #expect(q.current?.source == page1)
        #expect(q.add(page2) == .queued)
        #expect(q.add(text) == .queued)
        #expect(q.current?.source == page1)
        #expect(q.upNext.map(\.source) == [page2, text])
        #expect(q.items.map(\.source) == [page1, page2, text])
    }

    /// An article ends: the next one plays. Played items stay in the list; at the end nothing plays.
    @Test func advanceKeepsPlayedItems() {
        let q = ListeningQueue(file: file)
        q.add(page1); q.add(page2); q.add(text)
        q.advance()
        #expect(q.current?.source == page2)
        #expect(q.upNext.map(\.source) == [text])
        #expect(q.items.map(\.source) == [page1, page2, text])
        q.advance(); q.advance()
        #expect(q.current == nil)
        #expect(q.items.count == 3)
    }

    /// ⏪ in the player, at a track's start: the item before the one playing; the first has none.
    @Test func backToThePreviousItem() {
        let q = ListeningQueue(file: file)
        q.add(page1); q.add(page2); q.add(text)
        q.advance(); q.advance()
        #expect(q.current?.source == text)
        #expect(q.previous?.source == page2)
        q.back()
        #expect(q.current?.source == page2)
        q.back()
        #expect(q.current?.source == page1)
        #expect(q.previous == nil)
        q.back()   // nothing before: stays
        #expect(q.current?.source == page1)
        #expect(q.items.map(\.source) == [page1, page2, text])
    }

    /// ⏩ at the last item: nothing, unless the queue repeats; then the first item again.
    @Test func nextWrapsWhenTheQueueRepeats() {
        let q = ListeningQueue(file: file)
        q.add(page1); q.add(page2)
        q.advance()
        #expect(q.next == nil)
        q.repeatMode = .all
        #expect(q.next?.source == page1)
        q.advance()
        #expect(q.current?.source == page1)
        q.repeatMode = .one   // repeating one item: ⏩ still moves on
        #expect(q.next?.source == page2)
    }

    /// Repeating the queue, everything heard: it starts over from the first item, all of it unheard again.
    @Test func loopStartsOverFromTheFirst() {
        let q = ListeningQueue(file: file)
        q.add(page1); q.add(page2)
        q.finished(q.current!); q.advance(); q.finished(q.current!)
        #expect(q.nextUnfinished == nil)
        q.loop()
        #expect(q.current?.source == page1)
        #expect(q.nextUnfinished?.source == page2)
    }

    /// The repeat setting is kept across launches.
    @Test func repeatIsKept() {
        let q = ListeningQueue(file: file)
        q.add(page1)
        q.repeatMode = .one
        #expect(ListeningQueue(file: file).repeatMode == .one)
    }

    /// The queue list's three parts: played (before the one playing), playing, up next; heard ones marked. Stopped,
    /// the last one read counts as played.
    @Test func playedPlayingAndUpNext() {
        let q = ListeningQueue(file: file)
        q.add(page1); q.add(page2); q.add(text)
        q.finished(q.current!)
        q.advance()
        #expect(q.earlier.map(\.source) == [page1])
        #expect(q.current?.source == page2)
        #expect(q.upNext.map(\.source) == [text])
        #expect(q.heard(q.earlier[0]))
        #expect(!q.heard(q.current!))
        q.stop()
        #expect(q.earlier.map(\.source) == [page1, page2])
        #expect(q.upNext.map(\.source) == [text])
    }

    /// Picking any item plays it, earlier or later in the list; the list stays as it is.
    @Test func playAnyItem() {
        let q = ListeningQueue(file: file)
        q.add(page1); q.add(page2); q.add(text)
        q.play(q.items[2])
        #expect(q.current?.source == text)
        #expect(q.upNext.isEmpty)
        q.play(q.items[0])
        #expect(q.current?.source == page1)
        #expect(q.upNext.map(\.source) == [page2, text])
        #expect(q.items.count == 3)
    }

    /// Listen from History: played now and put right after what was playing, the rest of the list unchanged.
    @Test func playSomethingNewGoesAfterTheCurrentOne() {
        let q = ListeningQueue(file: file)
        q.add(page1); q.add(page2)
        q.play(text)
        #expect(q.current?.source == text)
        #expect(q.items.map(\.source) == [page1, text, page2])
        #expect(q.upNext.map(\.source) == [page2])
    }

    /// Removed only by hand: one by one, or all at once. What's playing goes on playing.
    @Test func removeByHand() {
        let q = ListeningQueue(file: file)
        q.add(page1); q.add(page2); q.add(text)
        q.remove(at: IndexSet(integer: 1))
        #expect(q.items.map(\.source) == [page1, text])
        q.removeAll()
        #expect(q.items.isEmpty)
        #expect(q.current?.source == page1)
        q.advance()
        #expect(q.current == nil)
    }

    @Test func reorder() {
        let q = ListeningQueue(file: file)
        q.add(page1); q.add(page2); q.add(text)
        q.move(from: IndexSet(integer: 2), to: 1)
        #expect(q.items.map(\.source) == [page1, text, page2])
        #expect(q.upNext.map(\.source) == [text, page2])
    }

    /// Reordered in the list shown without the playing item: that one stays where it is.
    @Test func reorderAroundThePlayingItem() {
        let q = ListeningQueue(file: file)
        q.add(page1); q.add(page2); q.add(text)
        q.reorder([q.items[2].id, q.items[1].id])
        #expect(q.items.map(\.source) == [page1, text, page2])
    }

    /// The list survives a relaunch; what was playing doesn't pop up again by itself, and resume goes on after it.
    @Test func keptAcrossLaunchesAndResumedWhereItStopped() {
        let q = ListeningQueue(file: file)
        q.add(page1); q.add(page2); q.add(text)
        let again = ListeningQueue(file: file)
        #expect(again.current == nil)
        #expect(again.items.map(\.source) == [page1, page2, text])
        #expect(again.upNext.map(\.source) == [page2, text])
        again.resume()
        #expect(again.current?.source == page2)
    }

    /// Stopped (Done): nothing plays; resume starts with the item after the one that was playing.
    @Test func stopThenResume() {
        let q = ListeningQueue(file: file)
        q.add(page1); q.add(page2)
        q.stop()
        #expect(q.current == nil)
        #expect(q.upNext.map(\.source) == [page2])
        q.resume()
        #expect(q.current?.source == page2)
    }

    /// The same page shared twice isn't listed twice.
    @Test func duplicatesAreNotQueued() {
        let q = ListeningQueue(file: file)
        q.add(page1); q.add(page2)
        #expect(q.add(page2) == .alreadyQueued)
        #expect(q.add(page1) == .alreadyQueued)
        #expect(q.items.count == 2)
    }

    /// Shared again after it was played (it's still listed): nothing is playing, so it plays, where it is.
    @Test func sharingAListedItemWhenIdlePlaysIt() {
        let q = ListeningQueue(file: file)
        q.add(page1); q.add(page2)
        q.stop()
        #expect(q.add(page1) == .playing)
        #expect(q.current?.source == page1)
        #expect(q.items.count == 2)
    }

    /// Added from History: it waits even when nothing is playing (not started out of the blue).
    @Test func enqueueOnlyQueues() {
        let q = ListeningQueue(file: file)
        #expect(q.enqueue(page1) == .queued)
        #expect(q.current == nil)
        #expect(q.enqueue(page1) == .alreadyQueued)
        #expect(q.upNext.map(\.source) == [page1])
    }

    /// What the list shows before a page is opened: its site; text: its first words.
    /// An article left unfinished (the player closed), then a voice memo played from History: the memo goes before
    /// the article, so the article carries on after it.
    @Test func playingFromHistoryGoesBeforeAnUnfinishedItem() {
        let q = ListeningQueue(file: file)
        let memo = ListeningQueue.Source.text("A voice memo")
        q.add(page1)          // playing
        q.stop()              // closed halfway: not finished
        q.play(memo)
        #expect(q.items.map(\.source) == [memo, page1])
        #expect(q.upNext.map(\.source) == [page1])
    }

    /// The same after an article that did play to the end: the memo goes after it (it isn't played again).
    @Test func playingFromHistoryGoesAfterAFinishedItem() {
        let q = ListeningQueue(file: file)
        let memo = ListeningQueue.Source.text("A voice memo")
        q.add(page1); q.add(page2)
        q.finished(q.current!)    // played to the end…
        q.stop()                  // …and the player closed
        q.play(memo)
        #expect(q.items.map(\.source) == [page1, memo, page2])
        #expect(q.upNext.map(\.source) == [page2])
    }

    /// What's on the phone: an article left halfway, then a voice memo listed after it (played from History before).
    /// The memo ends: the article plays, though it's above it in the list (finished items are skipped).
    @Test func afterAnItemEndsTheNextUnfinishedPlays() {
        let q = ListeningQueue(file: file)
        let memo = ListeningQueue.Source.text("A voice memo")
        q.add(page1); q.add(memo)      // the article playing, the memo after it
        q.stop()                       // the article left halfway
        q.play(q.items[1])             // the memo, where it is
        q.finished(q.current!)
        #expect(q.nextUnfinished?.source == page1)
        q.playOn()
        #expect(q.current?.source == page1)
    }

    /// Unfinished items after the current one come first; finished ones are skipped; nothing left: nothing plays.
    @Test func playOnSkipsFinishedItems() {
        let q = ListeningQueue(file: file)
        q.add(page1); q.add(page2); q.add(text)
        q.finished(q.items[1])         // page2 already heard
        q.finished(q.current!)         // page1 ends
        q.playOn()
        #expect(q.current?.source == text)
        q.finished(q.current!)
        #expect(q.nextUnfinished == nil)
        q.playOn()
        #expect(q.current == nil)
    }

    /// Which items played to the end is kept across launches.
    @Test func finishedIsKept() {
        let q = ListeningQueue(file: file)
        q.add(page1)
        q.finished(q.current!)
        q.stop()
        let again = ListeningQueue(file: file)
        again.play(text)
        #expect(again.items.map(\.source) == [page1, text])
    }

    @Test func titles() {
        #expect(ListeningQueue.Item(source: page1).title == "example.com")
        #expect(ListeningQueue.Item(source: text).title == "Перший абзац.")
    }
}
