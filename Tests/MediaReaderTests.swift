import Foundation
import Testing
@testable import Hovir

/// Any media file in, 16 kHz mono float samples out: what the recognizer eats.
struct MediaReaderTests {
    @Test func audioFileBecomes16kMonoSamples() async throws {
        let samples = try await MediaReader.samples16k(Fixture.url("tone-44k-stereo.wav"))
        // 1 s of audio -> 16 000 samples (a converter may round by a few frames)
        #expect(abs(samples.count - 16_000) < 200)
    }

    @Test func videoGivesItsSoundtrack() async throws {
        let samples = try await MediaReader.samples16k(Fixture.url("clip.mov"))
        #expect(abs(samples.count - 16_000) < 800)
        // a 440 Hz tone, not silence
        #expect(samples.map(abs).max() ?? 0 > 0.1)
    }

    @Test func silentVideoSaysItHasNoSound() async {
        await #expect(throws: MediaReader.Failure.noAudio) {
            try await MediaReader.samples16k(Fixture.url("mute.mov"))
        }
    }

    @Test func nonMediaFileIsUnsupported() async {
        await #expect(throws: MediaReader.Failure.unsupported) {
            try await MediaReader.samples16k(Fixture.url("notmedia.txt"))
        }
    }

    /// Telegram and WhatsApp voice messages
    @Test func oggOpusVoiceMessageIsRead() async throws {
        let samples = try await MediaReader.samples16k(Fixture.url("tone.ogg"))
        #expect(abs(samples.count - 16_000) < 800)
    }
}

enum Fixture {
    static func url(_ name: String) -> URL {
        Bundle(for: Marker.self).url(forResource: "Fixtures/" + name, withExtension: nil)!
    }
    private final class Marker {}
}
