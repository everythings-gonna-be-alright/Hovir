import AVFoundation

/// Microphone -> 16 kHz mono float32 (what tinyasr wants), delivered on the audio thread.
final class AudioCapture {
    /// Reused between starts (building one costs time); replaced by a fresh one only when a start fails, since
    /// an engine made before the session was configured can keep a stale route (Core Audio 'what').
    private var engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    var onSamples: (([Float]) -> Void)?

    var isRunning: Bool { engine.isRunning }

    /// how the last start went (DEBUG timing log): attempts and milliseconds
    private(set) var lastStart = ""

    /// Kept for callers; the engine is configured at start (a configuration prepared ahead goes stale
    /// whenever playback changes the hardware format, and then the start fails and retries).
    func prepare() {}

    /// Paused between recordings (not stopped): a paused engine keeps its audio hardware set up, so resuming
    /// takes milliseconds, while a full start after stop() took about a second. Nothing is recorded while
    /// paused. shutdown() releases everything (app in the background, session closed).
    private var paused = false
    private var configuredFormat: AVAudioFormat?

    func start() throws {
        let t0 = Date()
        func ms() -> Int { Int(Date().timeIntervalSince(t0) * 1000) }
        if paused, let f = configuredFormat, engine.inputNode.outputFormat(forBus: 0) == f {
            paused = false
            if (try? engine.start()) != nil {
                lastStart = "resumed \(ms()) ms"
                return
            }
        }
        paused = false
        do {
            try configure(fresh: false)
            try engine.start()
            lastStart = "1st try \(ms()) ms"
        } catch {
            do {
                // at once with a fresh engine (an old one can keep a stale route)
                try configure(fresh: true)
                try engine.start()
                lastStart = "2nd try (fresh) \(ms()) ms"
            } catch {
                // the route may still be settling right after activation: once more, shortly
                engine.stop()
                Thread.sleep(forTimeInterval: 0.25)
                try configure(fresh: true)
                try engine.start()
                lastStart = "3rd try (after pause) \(ms()) ms"
            }
        }
    }

    private func configure(fresh: Bool) throws {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        if fresh { engine = AVAudioEngine() }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { throw Recognizer.Failure(message: "no microphone input") }
        converter = AVAudioConverter(from: format, to: target)
        configuredFormat = format
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
            self?.convert(buffer)
        }
        engine.prepare()
    }

    /// Between recordings: pause (stays set up, records nothing).
    func stop() {
        guard engine.isRunning else { return }
        engine.pause()
        paused = true
    }

    /// Release the engine and its tap entirely.
    func shutdown() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        paused = false
        configuredFormat = nil
    }

    private func convert(_ buffer: AVAudioPCMBuffer) {
        guard let converter else { return }
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * target.sampleRate / buffer.format.sampleRate) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
        var consumed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if consumed {
                status.pointee = .noDataNow
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, out.frameLength > 0, let channel = out.floatChannelData else { return }
        onSamples?(Array(UnsafeBufferPointer(start: channel[0], count: Int(out.frameLength))))
    }
}
