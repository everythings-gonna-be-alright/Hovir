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
}
