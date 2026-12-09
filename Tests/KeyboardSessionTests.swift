import Foundation
import Testing
@testable import Hovir

/// Settings › Keyboard › Recording Mode: Standard, Instant, Through App.
struct KeyboardSessionTests {
    @Test func onlyWithMusicKeepsTheAppsSession() {
        #expect(KeyboardSession.minutes(mic: .standard, stayReady: 60) == 0)
        #expect(KeyboardSession.minutes(mic: .instant, stayReady: 60) == 0)
        #expect(KeyboardSession.minutes(mic: .withMusic, stayReady: 60) == 60)
        // nothing chosen yet, or a value not offered: 15 minutes
        #expect(KeyboardSession.minutes(mic: .withMusic, stayReady: 0) == 15)
        #expect(KeyboardSession.minutes(mic: .withMusic, stayReady: 7) == 15)
        #expect(KeyboardSession.durations == [5, 15, 60])
    }

    @Test func notKeptLeavesTheShortGrace() {
        #expect(KeyboardSession.backgroundGrace(minutes: 0) == 5)
        #expect(KeyboardSession.backgroundGrace(minutes: 5) == 300)
        #expect(KeyboardSession.backgroundGrace(minutes: 60) == 3600)
    }

    @Test func anIdleSessionEndsOnlyInTheBackgroundPastItsGrace() {
        #expect(!KeyboardSession.ends(idleFor: 10_000, minutes: 0, inFront: true))
        #expect(!KeyboardSession.ends(idleFor: 4, minutes: 0, inFront: false))
        #expect(KeyboardSession.ends(idleFor: 6, minutes: 0, inFront: false))
        #expect(!KeyboardSession.ends(idleFor: 899, minutes: 15, inFront: false))
        #expect(KeyboardSession.ends(idleFor: 901, minutes: 15, inFront: false))
    }

    @Test func standardPreparesTheMicEarlyOnlyWhenNothingPlays() {
        #expect(KeyboardSession.preparesAtLoad(mic: .standard, appSessionOpen: false, otherAudioPlaying: false))
        #expect(!KeyboardSession.preparesAtLoad(mic: .standard, appSessionOpen: false, otherAudioPlaying: true))
    }

    @Test func instantPreparesItWhateverPlays() {
        #expect(KeyboardSession.preparesAtLoad(mic: .instant, appSessionOpen: false, otherAudioPlaying: true))
        #expect(KeyboardSession.preparesAtLoad(mic: .instant, appSessionOpen: false, otherAudioPlaying: false))
    }

    @Test func withMusicLeavesTheMicToTheAppsOpenSession() {
        #expect(!KeyboardSession.preparesAtLoad(mic: .withMusic, appSessionOpen: true, otherAudioPlaying: false))
        #expect(!KeyboardSession.preparesAtLoad(mic: .instant, appSessionOpen: true, otherAudioPlaying: false))
        // no session open: as Standard
        #expect(KeyboardSession.preparesAtLoad(mic: .withMusic, appSessionOpen: false, otherAudioPlaying: false))
        #expect(!KeyboardSession.preparesAtLoad(mic: .withMusic, appSessionOpen: false, otherAudioPlaying: true))
    }

    @Test func onlyInstantOpensTheMicWithTheKeyboard() {
        #expect(KeyboardSession.keepsMicOpen(mic: .instant, appSessionOpen: false))
        #expect(!KeyboardSession.keepsMicOpen(mic: .standard, appSessionOpen: false))
        #expect(!KeyboardSession.keepsMicOpen(mic: .withMusic, appSessionOpen: false))
        // the app's session is open: the press goes to it, the keyboard's own mic stays closed
        #expect(!KeyboardSession.keepsMicOpen(mic: .instant, appSessionOpen: true))
    }
}
