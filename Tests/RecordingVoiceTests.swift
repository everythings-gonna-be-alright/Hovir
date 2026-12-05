import AVFoundation
import Foundation
import Testing
@testable import Hovir

/// Recordings in the player: each line plays its share of the audio; the main button's audio written to a file.
@MainActor
struct RecordingVoiceTests {
    @Test func linesShareTheAudioByCharacters() {
        let lines = ["abcd", "efghijkl", "mnop"]   // 4 + 8 + 4 characters over 16 s
        #expect(RecordingVoice.span(line: 0, of: lines, duration: 16) == 0..<4)
        #expect(RecordingVoice.span(line: 1, of: lines, duration: 16) == 4..<12)
        #expect(RecordingVoice.span(line: 2, of: lines, duration: 16) == 12..<16)
    }

    @Test func startsInsideALineFromASentence() {
        let lines = ["abcd", "efghijkl"]
        #expect(RecordingVoice.span(line: 1, of: lines, from: 4, duration: 12) == 8..<12)
        // out of range: clamped, never past the line or before it
        #expect(RecordingVoice.span(line: 1, of: lines, from: 99, duration: 12) == 12..<12)
        #expect(RecordingVoice.span(line: 5, of: lines, duration: 12).isEmpty)
    }

    @Test func writtenAudioPlaysBackAtItsLength() throws {
        let samples = (0..<32000).map { Float(sin(Double($0) * 0.05)) * 0.3 }   // 2 s at 16 kHz
        let name = try VoiceMemos.write(samples)
        defer { VoiceMemos.delete(name) }
        let player = try AVAudioPlayer(contentsOf: VoiceMemos.url(name))
        #expect(abs(player.duration - 2) < 0.15, "\(player.duration)")
    }

    @Test func aRecordingSaysWhereItIsInTheLine() {
        let voice = HeardVoice()
        let session = ReadingSession(article: Article(title: "", paragraphs: ["abcd", "efgh"], lang: "en", url: nil),
                                     target: nil, voice: voice, translator: NoTranslator())
        session.play()
        voice.heard = 0.5
        // half of the first of two equal lines: a quarter of the whole
        #expect(abs(session.position(at: .now) - 0.25) < 0.001)
        session.stop()
    }

    @Test func keyboardWAVBecomesAMemo() throws {
        // what the keyboard leaves in the App Group: 16 kHz mono 16-bit WAV
        let dir = FileManager.default.temporaryDirectory
        let wav = dir.appendingPathComponent("kb-test-\(UUID().uuidString.prefix(6)).wav")
        let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false)!
        do {   // the writer closed (its file finished) before it's read
            let file = try AVAudioFile(forWriting: wav, settings: format.settings, commonFormat: .pcmFormatInt16, interleaved: false)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 24000)!
            buffer.frameLength = 24000   // 1.5 s
            for i in 0..<24000 { buffer.int16ChannelData![0][i] = Int16(sin(Double(i) * 0.05) * 8000) }
            try file.write(from: buffer)
        }

        let name = try #require(VoiceMemos.importWAV(wav))
        defer { VoiceMemos.delete(name) }
        #expect(!FileManager.default.fileExists(atPath: wav.path), "the WAV is removed once filed")
        let player = try AVAudioPlayer(contentsOf: VoiceMemos.url(name))
        #expect(abs(player.duration - 1.5) < 0.15, "\(player.duration)")
    }

    /// A keyboard recording with no words heard: kept, titled as what it is (a keyboard recording, not a voice memo).
    @Test func keyboardRecordingWithoutWordsIsKept() throws {
        try FileManager.default.createDirectory(at: Bridge.keyboardAudioDir, withIntermediateDirectories: true)
        let name = "kb-test-\(UUID().uuidString.prefix(6)).wav"
        do {
            let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false)!
            let file = try AVAudioFile(forWriting: Bridge.keyboardAudioDir.appendingPathComponent(name), settings: format.settings,
                                       commonFormat: .pcmFormatInt16, interleaved: false)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32000)!
            buffer.frameLength = 32000
            try file.write(from: buffer)
        }
        let history = HistoryStore.shared
        let date = Date(timeIntervalSince1970: 1_000_000)   // easy to find, out of the way
        Bridge.queueHistory(QueuedDictation(text: "", lang: "en", date: date, duration: 2, audio: name))
        history.importFromKeyboard()

        let memo = try #require(history.items.first { $0.date == date })
        defer { history.delete(memo) }
        #expect(memo.text == "Keyboard Recording".localized)
        #expect(memo.kind == .keyboard)
        #expect(memo.recording != nil)
    }

    @Test func tapeKnowsItsLengthAndStaysInside() throws {
        let samples = (0..<48000).map { Float(sin(Double($0) * 0.03)) * 0.2 }   // 3 s
        let name = try VoiceMemos.write(samples)
        defer { VoiceMemos.delete(name) }
        let tape = try #require(TapeDeck(url: VoiceMemos.url(name)))
        #expect(abs(tape.duration - 3) < 0.15, "\(tape.duration)")
        // wound back from near the start, then stopped: never before 0 or past the end
        tape.run(at: 0.2, direction: -1, speed: 4)
        tape.pause()
        #expect((0...tape.duration).contains(tape.position))
        tape.stop()
    }

    @Test func queuedDictationsFromBeforeRecordingsStillDecode() throws {
        let old = #"[{"text":"hi","lang":"en","date":0,"duration":1}]"#
        let q = try JSONDecoder().decode([QueuedDictation].self, from: Data(old.utf8))
        #expect(q.first?.audio == nil)
    }

    @Test func recordingsAreOffUntilChosen() {
        let saved = Bridge.recordings
        defer { Bridge.recordings = saved }
        Bridge.recordings = .everywhere
        #expect(Bridge.recordings == .everywhere)
        Bridge.recordings = .off
        #expect(Bridge.recordings == .off)
    }

    @Test func entriesWithAudioAreVoiceNotes() {
        let memo = Dictation(text: "hi", date: .now, lang: "en", duration: 1, source: .memo, audio: "x.m4a")
        #expect(memo.kind == .voiceNote)
        #expect(memo.recording == nil, "the file isn't there")
    }
}

@MainActor
private final class HeardVoice: ReadingVoice {
    var heard: Double?
    var speed: Float = 1
    var lineProgress: Double? { heard }
    func say(_ text: String, lang: String) async -> Bool {
        try? await Task.sleep(for: .seconds(60))
        return true
    }
    func stop() {}
}

@MainActor
private final class NoTranslator: ReadingTranslator {
    func translate(_ text: String, from: String, to: String) async throws -> String { text }
}
