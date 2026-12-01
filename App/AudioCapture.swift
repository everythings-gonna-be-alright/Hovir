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

    /// The tap is installed and the engine prepared, ready for start() (which then only starts it).
    private var prepared = false

    /// Everything but starting: called ahead of time (warm session), so a press only starts the engine.
    func prepare() {
        guard !prepared, !engine.isRunning else { return }
        prepared = (try? configure(fresh: false)) != nil
    }

    func start() throws {
        do {
            if !prepared { try configure(fresh: false) }
            prepared = false
            try engine.start()
        } catch {
            // the route may still be settling right after activation: once more, shortly, with a fresh engine
            // (this runs on the service's audio queue, never the main thread)
            prepared = false
            engine.stop()
            Thread.sleep(forTimeInterval: 0.3)
            try configure(fresh: true)
            try engine.start()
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
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
            self?.convert(buffer)
        }
        engine.prepare()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        prepared = false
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
