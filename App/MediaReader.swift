import AVFoundation

/// Any audio file, or the soundtrack of a video, as 16 kHz mono float samples (what the recognizer eats),
/// delivered in chunks so an hour-long recording never sits in memory at once.
///
/// Two decoders behind one interface: Core Audio's file reader for audio files (it also reads Ogg Opus, the
/// format of Telegram and WhatsApp voice messages, which AVAsset can't), AVAssetReader for everything it
/// can't open: videos (mov, mp4) and their soundtracks.
struct MediaReader {
    enum Failure: LocalizedError, Equatable {
        case unsupported
        case noAudio

        var errorDescription: String? {
            switch self {
            case .unsupported: "This audio format isn't supported.".localized
            case .noAudio: "This video has no sound.".localized
            }
        }
    }

    static let sampleRate: Double = 16000

    /// Length in seconds.
    let duration: TimeInterval
    private let source: Source

    private enum Source {
        case file(AVAudioFile)
        case asset(AVURLAsset, AVAssetTrack)
    }

    static func open(_ url: URL) async throws -> MediaReader {
        if let file = try? AVAudioFile(forReading: url) {
            return MediaReader(duration: Double(file.length) / file.processingFormat.sampleRate, source: .file(file))
        }
        let asset = AVURLAsset(url: url)
        guard (try? await asset.load(.isReadable)) == true else { throw Failure.unsupported }
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw Failure.noAudio }
        let duration = (try? await asset.load(.duration).seconds) ?? 0
        return MediaReader(duration: duration.isFinite ? duration : 0, source: .asset(asset, track))
    }

    /// Calls body with consecutive chunks and the share read so far (0...1).
    func forEachChunk(_ body: ([Float], Double) throws -> Void) throws {
        switch source {
        case .file(let file): try Self.read(file, body)
        case .asset(let asset, let track): try Self.read(asset, track, duration: duration, body)
        }
    }

    /// The whole file at once (short clips, tests).
    static func samples16k(_ url: URL) async throws -> [Float] {
        var all: [Float] = []
        try await open(url).forEachChunk { chunk, _ in all += chunk }
        return all
    }

    // MARK: decoders

    private static var outFormat: AVAudioFormat {
        AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)!
    }

    private static func read(_ file: AVAudioFile, _ body: ([Float], Double) throws -> Void) throws {
        let inFormat = file.processingFormat, outFormat = Self.outFormat
        guard let converter = AVAudioConverter(from: inFormat, to: outFormat),
              let inBuffer = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: 32768) else { throw Failure.unsupported }
        let total = Double(max(file.length, 1))
        func emit(_ buffer: AVAudioPCMBuffer, _ progress: Double) throws {
            guard buffer.frameLength > 0, let ch = buffer.floatChannelData else { return }
            try body(Array(UnsafeBufferPointer(start: ch[0], count: Int(buffer.frameLength))), progress)
        }
        file.framePosition = 0
        while file.framePosition < file.length {
            try file.read(into: inBuffer, frameCount: 32768)
            if inBuffer.frameLength == 0 { break }
            let capacity = AVAudioFrameCount(Double(inBuffer.frameLength) * sampleRate / inFormat.sampleRate) + 256
            guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { break }
            var given = false
            var error: NSError?
            // the converter keeps its state between calls (.noDataNow, not end of stream) until the last one
            converter.convert(to: out, error: &error) { _, status in
                if given { status.pointee = .noDataNow; return nil }
                given = true
                status.pointee = .haveData
                return inBuffer
            }
            if let error { throw error }
            try emit(out, min(Double(file.framePosition) / total, 0.99))
        }
        if let tail = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: 4096) {
            converter.convert(to: tail, error: nil) { _, status in status.pointee = .endOfStream; return nil }
            try emit(tail, 1)
        }
    }

    /// AVAssetReader converts (and mixes down) to 16 kHz mono float itself.
    private static func read(_ asset: AVURLAsset, _ track: AVAssetTrack, duration: TimeInterval,
                             _ body: ([Float], Double) throws -> Void) throws {
        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: asset) } catch { throw Failure.unsupported }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
        ])
        guard reader.canAdd(output) else { throw Failure.unsupported }
        reader.add(output)
        guard reader.startReading() else { throw Failure.unsupported }
        defer { reader.cancelReading() }
        var read = 0
        while let sample = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            var length = 0
            var pointer: UnsafeMutablePointer<CChar>?
            guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length,
                                              dataPointerOut: &pointer) == kCMBlockBufferNoErr, let pointer else { continue }
            let count = length / MemoryLayout<Float>.size
            let chunk = pointer.withMemoryRebound(to: Float.self, capacity: count) { Array(UnsafeBufferPointer(start: $0, count: count)) }
            read += count
            try body(chunk, duration > 0 ? min(Double(read) / (duration * sampleRate), 0.99) : 0)
        }
        if reader.status == .failed { throw Failure.unsupported }
        try body([], 1)
    }
}
