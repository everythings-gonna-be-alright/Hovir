import CoreGraphics
import Testing
@testable import Hovir

/// History's kind chips (after All) in the order the user dragged them into, saved by name.
struct KindChipOrderTests {
    @Test func standardOrderWhenNothingSaved() {
        #expect(KindChipOrder.decode("") == [.article, .keyboard, .conversation, .voiceNote])
    }

    @Test func savedOrderRoundTrips() {
        let order: [Dictation.Kind] = [.voiceNote, .conversation, .article, .keyboard]
        #expect(KindChipOrder.decode(KindChipOrder.encode(order)) == order)
    }

    /// a kind added in a later version joins at its standard place's end; unknown and repeated names are dropped
    @Test func missingKindsJoinAndUnknownOnesGo() {
        #expect(KindChipOrder.decode("voiceNote,keyboard") == [.voiceNote, .keyboard, .article, .conversation])
        #expect(KindChipOrder.decode("podcast,keyboard,keyboard") == [.keyboard, .article, .conversation, .voiceNote])
    }

    /// dropped onto another chip, a chip takes its place (as the group chips)
    @Test func movingTakesTheTargetsPlace() {
        let order: [Dictation.Kind] = [.article, .keyboard, .conversation, .voiceNote]
        #expect(KindChipOrder.move(.voiceNote, to: .article, in: order) == [.voiceNote, .article, .keyboard, .conversation])
        #expect(KindChipOrder.move(.article, to: .conversation, in: order) == [.keyboard, .conversation, .article, .voiceNote])
        #expect(KindChipOrder.move(.keyboard, to: .keyboard, in: order) == order)
    }

    /// held and slid: the chip passes each neighbour whose middle the finger crosses, one or several
    @Test func slidingPastNeighbours() {
        let order: [Dictation.Kind] = [.article, .keyboard, .conversation, .voiceNote]
        let mids: [Dictation.Kind: CGFloat] = [.article: 100, .keyboard: 200, .conversation: 300, .voiceNote: 400]
        #expect(KindChipOrder.dragged(.article, to: 150, mids: mids, in: order) == order)  // not past Keyboard's middle
        #expect(KindChipOrder.dragged(.article, to: 210, mids: mids, in: order) == [.keyboard, .article, .conversation, .voiceNote])
        #expect(KindChipOrder.dragged(.article, to: 410, mids: mids, in: order) == [.keyboard, .conversation, .voiceNote, .article])
        #expect(KindChipOrder.dragged(.voiceNote, to: 90, mids: mids, in: order) == [.voiceNote, .article, .keyboard, .conversation])
    }

    /// a held chip's place is worked out, not measured (its own shift showed in its measure: the app hung)
    @Test func middlesFromWidths() {
        let w: [Dictation.Kind: CGFloat] = [.article: 80, .keyboard: 100, .conversation: 90, .voiceNote: 60]
        let m = KindChipOrder.middles([.keyboard, .article, .voiceNote, .conversation], widths: w, start: 50, spacing: 6)
        #expect(m[.keyboard] == 100)      // 50 + 100/2
        #expect(m[.article] == 196)       // 50 + 100 + 6 + 80/2
        #expect(m[.voiceNote] == 272)     // 236 + 6 + 30
        #expect(m[.conversation] == 353)  // 302 + 6 + 45
    }
}
