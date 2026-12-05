import Foundation
import Testing
@testable import Hovir

/// What a History entry is called. A recording kept with a keyboard dictation (Keep Recordings › Main Screen and
/// Keyboard) is both a keyboard entry and a recording: "Keyboard Recording", shown with the keyboard entries. It was
/// called a "Voice Memo", like a recording made in the app.
struct HistoryKindTests {
    @Test func keyboardWithItsRecordingIsAKeyboardRecording() {
        #expect(Dictation.typeName(kind: .keyboard, hasRecording: true) == "Keyboard Recording")
        #expect(Dictation.recordingTitle(fromKeyboard: true) == "Keyboard Recording")
    }

    @Test func appRecordingsStayVoiceMemos() {
        #expect(Dictation.typeName(kind: .voiceNote, hasRecording: true) == "Voice Memo")
        #expect(Dictation.recordingTitle(fromKeyboard: false) == "Voice Memo")
    }

    @Test func withoutARecordingItsKind() {
        #expect(Dictation.typeName(kind: .keyboard, hasRecording: false) == "Keyboard")
        #expect(Dictation.typeName(kind: .voiceNote, hasRecording: false) == "Voice Note")
        #expect(Dictation.typeName(kind: .article, hasRecording: false) == "Article")
    }

    /// Still filed with the keyboard entries (its badge, the Keyboard filter), not with voice notes.
    @Test func filedWithTheKeyboard() {
        let d = Dictation(text: "привіт", date: Date(), lang: "uk", duration: 2, source: .keyboard, audio: "x.m4a")
        #expect(d.kind == .keyboard)
    }
}
