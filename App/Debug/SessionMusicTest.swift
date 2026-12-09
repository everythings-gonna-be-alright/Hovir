#if DEBUG
import AVFoundation

/// DEBUG: which way of opening the app's mic session leaves another app's music playing (AirPods: the session as
/// DictationService set it stopped Apple Music at setActive, though it mixes with others). Each round waits for music
/// (another app playing), activates the session its way, records 3 s from the mic, and notes whether the music still
/// plays; then lets the session go and waits for the music again (start it by hand if it stays paused).
/// HOVIR_SESSION_TEST=1 (the app's own warm-up is off meanwhile). Results: "Hovir session-music …" and
/// Documents/session-music.log.
final class SessionMusicTest {
    static var running: SessionMusicTest?
    private var log = ""
    private let queue = DispatchQueue(label: "session-music-test")

    /// A: as DictationService (mix, speaker, A2DP, the phone's mic preferred). B: the same, no preferred input.
    /// C: mix and A2DP only. D: AirPods' own mic in high quality (iOS 26+: HFP allowed, high-quality recording).
    static let variants = ["A-as-the-app", "B-no-preferred-input", "C-mix-a2dp-only", "D-airpods-mic-high-quality"]

    static func start() {
        let t = SessionMusicTest()
        running = t
        t.queue.async {
            for round in 0..<2 { for v in variants { t.run(v, round: round) } }
            t.say("done")
        }
    }

    private var playing: Bool { AVAudioSession.sharedInstance().isOtherAudioPlaying }

    private func run(_ variant: String, round: Int) {
        var waited = 0
        while !playing {
            if waited % 10 == 0 { say("  waiting for music (start it in another app)") }
            Thread.sleep(forTimeInterval: 1); waited += 1
        }
        Thread.sleep(forTimeInterval: 3)
        guard playing else { return run(variant, round: round) }
        let session = AVAudioSession.sharedInstance()
        var notes: [String] = []
        do {
            var options: AVAudioSession.CategoryOptions = [.mixWithOthers, .allowBluetoothA2DP]
            if variant.hasPrefix("A") || variant.hasPrefix("B") { options.insert(.defaultToSpeaker) }
            if variant.hasPrefix("D") {
                options.insert(.allowBluetoothHFP)
                if #available(iOS 26.0, *) { options.insert(.bluetoothHighQualityRecording) }
            }
            let t0 = CACurrentMediaTime()
            try session.setCategory(.playAndRecord, mode: .default, options: options)
            if variant.hasPrefix("A") { try? session.setPreferredInput(session.availableInputs?.first { $0.portType == .builtInMic }) }
            try session.setActive(true)
            notes.append(String(format: "active in %.0f ms, music %@", (CACurrentMediaTime() - t0) * 1000, playing ? "on" : "OFF"))
            let engine = AVAudioEngine()
            let input = engine.inputNode
            var buffers = 0
            var peak: Float = 0
            input.installTap(onBus: 0, bufferSize: 2048, format: input.outputFormat(forBus: 0)) { buffer, _ in
                buffers += 1
                if let d = buffer.floatChannelData?[0] { for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(d[i])) } }
            }
            try engine.start()
            notes.append(String(format: "mic running after %.0f ms", (CACurrentMediaTime() - t0) * 1000))
            for at in [0.5, 1.0, 2.0, 3.0] {
                Thread.sleep(forTimeInterval: at == 0.5 ? 0.5 : (at == 1.0 ? 0.5 : 1.0))
                notes.append(String(format: "%.1f s music %@", at, playing ? "on" : "OFF"))
            }
            let kept = playing
            let route = session.currentRoute
            let ports = "in [" + route.inputs.map { "\($0.portType.rawValue):\($0.portName)" }.joined(separator: ",") + "] out ["
                + route.outputs.map { "\($0.portType.rawValue):\($0.portName)" }.joined(separator: ",") + "]"
            input.removeTap(onBus: 0)
            engine.stop()
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            say("  \(variant): " + notes.joined(separator: "; "))
            say(String(format: "result %@ round %d: music %@, mic %d buffers, peak %.0f dB, %@, %d Hz", variant, round + 1,
                       kept ? "KEPT PLAYING" : "STOPPED", buffers, 20 * log10(max(peak, 1e-6)), ports, Int(session.sampleRate)))
        } catch {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            say("error \(variant): \(error) (\(notes.joined(separator: "; ")))")
        }
        Thread.sleep(forTimeInterval: 2)
    }

    private func say(_ s: String) {
        NSLog("Hovir session-music %@", s)
        log += s + "\n"
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("session-music.log")
        try? log.write(to: url, atomically: true, encoding: .utf8)
    }
}
#endif
