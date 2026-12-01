import AVFoundation
import SwiftUI
import UIKit

/// Optional "natural voice": Supertonic 3 (Supertone, OpenRAIL-M) reading translations aloud in the app.
/// The ~400 MB model is downloaded once from Hugging Face (pinned revision) into Application Support and runs in
/// the app's own process on ONNX Runtime with Core ML on the GPU (CPU+GPU, never the Neural Engine). It is loaded
/// and warmed up as soon as it is installed, so a phrase never waits on it. The keyboard keeps Apple's voices:
/// this model doesn't fit an extension's memory.
@MainActor
final class NaturalVoice: NSObject, ObservableObject {
    static let shared = NaturalVoice()

    enum Status: Equatable { case notInstalled, downloading(Double), installed, failed(String) }
    /// The model in memory: loading (fraction) -> ready; failed: Apple's voice is used instead.
    enum Engine: Equatable { case unloaded, loading(Double), ready, failed(String) }

    @Published private(set) var status: Status = .notInstalled
    @Published private(set) var engine: Engine = .unloaded
    @AppStorage("naturalVoiceOn") var enabled = true {
        didSet { if enabled { preload() } }
    }
    @AppStorage("naturalVoiceName") var voice = "F1"

    static let voices: [(id: String, name: String)] = (1...5).map { ("F\($0)", String(format: "Female %d".localized, $0)) } + (1...5).map { ("M\($0)", String(format: "Male %d".localized, $0)) }
    /// Supertone/supertonic-3 at the commit tested; files can't change under the app.
    private static let revision = "3cadd1ee6394adea1bd021217a0e650ede09a323"
    private static let modelFiles: [(path: String, mb: Double)] = [
        ("onnx/tts.json", 0.01), ("onnx/unicode_indexer.json", 0.3), ("onnx/duration_predictor.onnx", 3.7),
        ("onnx/text_encoder.onnx", 36.4), ("onnx/vector_estimator.onnx", 256.5), ("onnx/vocoder.onnx", 101.4),
    ] + voices.map { ("voice_styles/\($0.id).json", 0.05) }
    static let downloadMB = Int(modelFiles.reduce(0) { $0 + $1.mb }.rounded())

    nonisolated static var dir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("supertonic3", isDirectory: true)
    }
    /// Core ML's compiled models (rebuilt if the system clears caches)
    /// Bytes the natural voice takes on this iPhone: the model and its compiled GPU copies (~1.1 GB).
    nonisolated static func diskUsage() -> Int64 {
        var total: Int64 = 0
        for root in [dir, cacheDir] {
            guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { continue }
            for case let url as URL in files {
                total += Int64((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
            }
        }
        return total
    }

    nonisolated static var cacheDir: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("supertonic3-coreml", isDirectory: true)
    }

    /// The engine lives on this queue only.
    private let queue = DispatchQueue(label: "hovir.tts", qos: .userInitiated)
    nonisolated(unsafe) private var tts: Supertonic?  // queue only
    private var loading = false
    private var request = 0  // bumps on every speak/stop: a stale result is dropped
    private let audioEngine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    /// faster playback without the chipmunk voice (time-stretched, pitch kept)
    private let timePitch = AVAudioUnitTimePitch()

    /// 1 = normal, up to 2; applies to what is playing now too.
    func setSpeed(_ speed: Float) { timePitch.rate = speed }
    private var engineFormat: AVAudioFormat?

    override private init() {
        super.init()
        status = Self.isInstalled ? .installed : .notInstalled
    }

    private static var isInstalled: Bool {
        modelFiles.allSatisfy { FileManager.default.fileExists(atPath: dir.appendingPathComponent($0.path).path) }
    }

    var ready: Bool {
        guard status == .installed, enabled else { return false }
        if case .failed = engine { return false }
        return true
    }

    // MARK: download

    /// Partial downloads that a killed or failed download left in tmp (90 MB seen): cleared at launch, when
    /// no download is running.
    static func clearStaleDownloads() {
        let tmp = FileManager.default.temporaryDirectory
        guard let files = try? FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil) else { return }
        for f in files where f.lastPathComponent.hasPrefix("CFNetworkDownload_") { try? FileManager.default.removeItem(at: f) }
    }

    func download() {
        switch status {
        case .notInstalled, .failed: break
        default: return
        }
        status = .downloading(0)
        Task {
            do {
                let total = Self.modelFiles.reduce(0) { $0 + $1.mb }
                var done = 0.0
                for file in Self.modelFiles {
                    let dest = Self.dir.appendingPathComponent(file.path)
                    if !FileManager.default.fileExists(atPath: dest.path) {
                        let url = URL(string: "https://huggingface.co/Supertone/supertonic-3/resolve/\(Self.revision)/\(file.path)")!
                        let base = done
                        try await Self.fetch(url, to: dest) { fraction in
                            self.status = .downloading((base + fraction * file.mb) / total)
                        }
                    }
                    done += file.mb
                    status = .downloading(done / total)
                }
                var root = Self.dir
                var values = URLResourceValues()
                values.isExcludedFromBackup = true  // re-downloadable, keep it out of iCloud backups
                try? root.setResourceValues(values)
                status = .installed
                preload()
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
    }

    /// One file with progress; written atomically so a cut-off download never looks installed.
    private static func fetch(_ url: URL, to dest: URL, progress: @escaping @MainActor (Double) -> Void) async throws {
        let (tmp, response): (URL, URLResponse) = try await withCheckedThrowingContinuation { cont in
            let task = URLSession.shared.downloadTask(with: url) { tmp, response, error in
                if let error { return cont.resume(throwing: error) }
                // the temp file is deleted when this handler returns: move it first
                let keep = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                do { try FileManager.default.moveItem(at: tmp!, to: keep); cont.resume(returning: (keep, response!)) }
                catch { cont.resume(throwing: error) }
            }
            let timer = Timer(timeInterval: 0.3, repeats: true) { t in
                if task.state != .running { t.invalidate(); return }
                let f = task.countOfBytesExpectedToReceive > 0
                    ? Double(task.countOfBytesReceived) / Double(task.countOfBytesExpectedToReceive) : 0
                Task { @MainActor in progress(f) }
            }
            RunLoop.main.add(timer, forMode: .common)
            task.resume()
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        _ = try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tmp, to: dest)
    }

    func delete() {
        stop()
        unload()
        try? FileManager.default.removeItem(at: Self.dir)
        try? FileManager.default.removeItem(at: Self.cacheDir)
        status = .notInstalled
    }

    // MARK: speaking

    /// false: not available, the caller falls back to Apple's voice.
    /// Sentence by sentence: the first one plays while the rest are synthesized, so speech starts after one
    /// sentence's synthesis rather than the whole text's.
    func speak(_ text: String, lang: String) -> Bool {
        guard ready else { return false }
        preload()
        request += 1
        let mine = request, voice = self.voice
        // short pieces: the model's memory grows steeply with length (120 characters peaked at ~1 GB on an iPhone)
        let pieces = Supertonic.chunks(text, maxLen: 80)
        queue.async { [weak self] in
            // runs after loading (same queue)
            guard let self, let tts = self.tts else {
                DispatchQueue.main.async { if self?.request == mine { Speaker.shared.speakSystem(text, lang: lang) } }
                return
            }
            var first = true
            defer {
                // every sentence handed to the player: playback ends when the queue drains
                DispatchQueue.main.async { if self.request == mine { self.allQueued = true; self.finishIfDrained() } }
            }
            for piece in pieces.isEmpty ? [text] : pieces {
                // stopped or replaced meanwhile: don't synthesize the rest
                if DispatchQueue.main.sync(execute: { self.request != mine }) { return }
                #if DEBUG
                let t0 = Date()
                #endif
                #if DEBUG
                Self.log("piece (\(piece.count)): \(piece)")
                #endif
                let result = Result { try tts.synthesize(piece, lang: lang, voice: voice) }
                let isFirst = first
                first = false
                DispatchQueue.main.async {
                    guard self.request == mine else { return }
                    switch result {
                    case .success(let samples):
                        #if DEBUG
                        Self.log("synth \(Int(Date().timeIntervalSince(t0) * 1000)) ms for \(samples.count * 1000 / tts.sampleRate) ms of audio")
                        #endif
                        self.enqueue(samples, sampleRate: tts.sampleRate, restart: isFirst)
                    case .failure(let error):
                        NSLog("Hovir natural voice: %@", error.localizedDescription)
                        if isFirst { Speaker.shared.speakSystem(text, lang: lang) }
                    }
                }
            }
        }
        return true
    }

    /// The models run on the CPU (the app is reading in the background, where iOS refuses GPU work).
    private(set) var onCPU = false

    /// Moves the voice to the CPU (on: reading on with the screen locked) or back to the GPU. The models are
    /// swapped on the voice's own queue, so lines already asked for wait for the new ones instead of failing.
    func useCPU(_ on: Bool) {
        guard on != onCPU, status == .installed, enabled else { return }
        onCPU = on
        queue.async { [weak self] in
            guard let self else { return }
            let t0 = Date()
            self.tts = nil   // first: never both sets of models in memory at once
            self.tts = try? Supertonic(dir: Self.dir, cacheDir: Self.cacheDir, cpuOnly: on) { _, _ in }
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            DispatchQueue.main.async { Self.log("moved to \(on ? "CPU" : "GPU") in \(ms) ms") }
        }
    }

    /// Loads the model and warms it up (Core ML compiles on first use), off the main thread.
    func preload() {
        guard status == .installed, enabled, !loading, engine != .ready else { return }
        if case .failed = engine { return }
        loading = true
        engine = .loading(0)
        queue.async { [weak self] in
            guard let self, self.tts == nil else { return }
            let t0 = Date()
            do {
                let tts = try Supertonic(dir: Self.dir, cacheDir: Self.cacheDir, cpuOnly: self.onCPU) { step, of in
                    DispatchQueue.main.async { if self.loading { self.engine = .loading(Double(step) / Double(of + 1)) } }
                }
                _ = try tts.synthesize("Hi.", lang: "en", voice: "F1")  // warm-up
                self.tts = tts
                let ms = Int(Date().timeIntervalSince(t0) * 1000)
                DispatchQueue.main.async {
                    self.loading = false
                    self.engine = .ready
                    Self.log("ready in \(ms) ms")
                }
            } catch {
                DispatchQueue.main.async {
                    self.loading = false
                    self.engine = .failed(error.localizedDescription)
                    Self.log("load failed: \(error)")
                }
            }
        }
    }

    func stop() {
        request += 1
        pending = 0
        allQueued = false
        playerNode.stop()
    }

    /// sentences scheduled but not yet played, and whether synthesis of the current text is complete
    private var pending = 0
    private var allQueued = false

    private func finishIfDrained() {
        if allQueued && pending == 0 { Speaker.shared.didFinishSpeaking() }
    }

    private func unload() {
        request += 1
        queue.async { self.tts = nil }
        loading = false
        engine = .unloaded
    }

    /// Plays synthesized sentences back to back (an engine queue: the next one starts the moment the
    /// previous ends). restart: a new text, drop whatever was still queued.
    private func enqueue(_ samples: [Float], sampleRate: Int, restart: Bool) {
        let session = AVAudioSession.sharedInstance()
        // the dictation session (play-and-record) plays fine; without one, take a playback session so
        // the voice is heard even with the silent switch on
        if restart, DictationService.shared.state == .off, !DictationService.shared.micSessionActive {
            try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try? session.setActive(true)
        }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(sampleRate), channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        if engineFormat != format {
            audioEngine.stop()
            if engineFormat == nil { audioEngine.attach(playerNode); audioEngine.attach(timePitch) }
            audioEngine.connect(playerNode, to: timePitch, format: format)
            audioEngine.connect(timePitch, to: audioEngine.mainMixerNode, format: format)
            engineFormat = format
        }
        if restart { playerNode.stop(); pending = 0; allQueued = false }
        if !audioEngine.isRunning { try? audioEngine.start() }
        pending += 1
        let mine = request
        playerNode.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.request == mine else { return }
                self.pending = max(0, self.pending - 1)
                self.finishIfDrained()
            }
        }
        if !playerNode.isPlaying { playerNode.play() }
        Speaker.shared.didStartSpeaking()
    }

    /// 16-bit mono WAV in memory.
    private static func wav(_ samples: [Float], sampleRate: Int) -> Data {
        var d = Data(capacity: 44 + samples.count * 2)
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        let bytes = samples.count * 2
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + bytes); d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1); u32(sampleRate); u32(sampleRate * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(bytes)
        for s in samples {
            let v = Int16(max(-1, min(1, s)) * 32767)
            withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) }
        }
        return d
    }

    private static func log(_ s: String) {
        #if DEBUG
        FileHandle.standardError.write(Data("HovirTTS \(s)\n".utf8))
        #endif
    }
}
