#if DEBUG
import AVFoundation
import UIKit

/// HOVIR_AUDIO_RESET=<seconds>: after that long, iOS's "audio service restarted" notification as if it came (the
/// app's handling, not the restart itself: Settings › Developer › Reset Media Services does that on a device), then
/// whatever was running is started again, logging ("Hovir audioreset") each step: with HOVIR_TEST_WAV +
/// HOVIR_AUTOSTART, dictation; with HOVIR_LISTEN_TEXT, the player.
enum AudioResetTest {
    @MainActor static func run() async {
        guard let s = ProcessInfo.processInfo.environment["HOVIR_AUDIO_RESET"].flatMap(Double.init) else { return }
        let dictation = DictationService.shared
        func log(_ step: String) {
            let reading = NowPlaying.shared.model?.session.map { "\($0.state)" } ?? "-"
            NSLog("Hovir audioreset: %@: dictation %@, mic session %@, voice %@, reading %@", step, dictation.state.rawValue,
                  dictation.micSessionActive ? "on" : "off", "\(Speaker.shared.phase)", reading)
        }
        try? await Task.sleep(for: .seconds(s))
        let wasDictating = dictation.state == .listening, wasReading = NowPlaying.shared.model?.session?.state == .playing
        log("before")
        NotificationCenter.default.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        try? await Task.sleep(for: .seconds(2))
        log("after the reset")
        if wasDictating { dictation.startSession(listen: true) }
        if wasReading { NowPlaying.shared.model?.session?.play() }
        try? await Task.sleep(for: .seconds(4))
        log("started again")
    }
}
#endif
