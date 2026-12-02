import AVFoundation
import AudioToolbox

/// Microphone -> 16 kHz mono float32 (what tinyasr wants), delivered on its own queue.
///
/// An AudioQueue, not AVAudioEngine: measured on an iPhone 16 Pro, AVAudioEngine.start() took ~1.1 s before
/// the first audio arrived (whatever the session settings), an AudioQueue 50-110 ms. The queue also converts
/// to 16 kHz itself, so no converter is needed.
final class AudioCapture {
    var onSamples: (([Float]) -> Void)?

    private var queue: AudioQueueRef?
    private let callbackQueue = DispatchQueue(label: "hovir.mic", qos: .userInteractive)
    private static let sampleRate: Double = 16000
    /// 100 ms per buffer, three in flight
    private static let framesPerBuffer: UInt32 = 1600
    private static let bufferCount = 3

    /// how the last start went (DEBUG timing log)
    private(set) var lastStart = ""

    var isRunning: Bool { queue != nil }

    /// Kept for callers: an AudioQueue needs no preparation.
    func prepare() {}

    func start() throws {
        let t0 = Date()
        do {
            try startOnce()
            lastStart = "audio queue \(Int(Date().timeIntervalSince(t0) * 1000)) ms"
        } catch {
            // the route may still be settling right after activation: once more, shortly
            shutdown()
            Thread.sleep(forTimeInterval: 0.2)
            try startOnce()
            lastStart = "audio queue, 2nd try \(Int(Date().timeIntervalSince(t0) * 1000)) ms"
        }
    }

    private func startOnce() throws {
        shutdown()
        var format = AudioStreamBasicDescription(
            mSampleRate: Self.sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsFloat | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
            mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        var newQueue: AudioQueueRef?
        let status = AudioQueueNewInputWithDispatchQueue(&newQueue, &format, 0, callbackQueue) { [weak self] q, buffer, _, _, _ in
            let frames = Int(buffer.pointee.mAudioDataByteSize) / MemoryLayout<Float>.size
            if frames > 0 {
                let data = buffer.pointee.mAudioData.assumingMemoryBound(to: Float.self)
                self?.onSamples?(Array(UnsafeBufferPointer(start: data, count: frames)))
            }
            AudioQueueEnqueueBuffer(q, buffer, 0, nil)  // back for the next 100 ms
        }
        guard status == noErr, let q = newQueue else { throw Self.failure("create", status) }
        let bytes = Self.framesPerBuffer * 4
        for _ in 0..<Self.bufferCount {
            var buffer: AudioQueueBufferRef?
            let s = AudioQueueAllocateBuffer(q, bytes, &buffer)
            guard s == noErr, let buffer else { AudioQueueDispose(q, true); throw Self.failure("buffer", s) }
            AudioQueueEnqueueBuffer(q, buffer, 0, nil)
        }
        let s = AudioQueueStart(q, nil)
        guard s == noErr else { AudioQueueDispose(q, true); throw Self.failure("start", s) }
        queue = q
    }

    /// Between recordings and when the session closes: the queue is released, the mic is off.
    func stop() { shutdown() }

    func shutdown() {
        guard let q = queue else { return }
        queue = nil
        AudioQueueStop(q, true)
        AudioQueueDispose(q, true)
    }

    private static func failure(_ step: String, _ status: OSStatus) -> Recognizer.Failure {
        Recognizer.Failure(message: "microphone \(step) failed (\(status))")
    }
}
