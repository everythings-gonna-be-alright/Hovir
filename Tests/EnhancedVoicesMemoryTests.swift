import Testing
@testable import Hovir

/// Both enhanced voices (HolosTTS ~550 MB, Kokoro ~650 MB) stay in memory when the app has room: a Ukrainian ⇄ English
/// conversation then never waits for a voice to load again. Short of room, the other one goes first, as before.
struct EnhancedVoicesMemoryTests {
    @Test func keepsBothWithRoomToSpare() {
        #expect(NaturalVoice.keepsBoth(availableMB: 3000, loadingMB: 650))
        #expect(NaturalVoice.keepsBoth(availableMB: 1250, loadingMB: 650))
    }

    @Test func dropsTheOtherWhenTight() {
        #expect(!NaturalVoice.keepsBoth(availableMB: 1200, loadingMB: 650))
        #expect(!NaturalVoice.keepsBoth(availableMB: 900, loadingMB: 550))
        #expect(!NaturalVoice.keepsBoth(availableMB: 0, loadingMB: 550))
    }
}
