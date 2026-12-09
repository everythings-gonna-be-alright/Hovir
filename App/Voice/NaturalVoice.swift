import AVFoundation
import SwiftUI
import UIKit

/// Optional "natural voice": Supertonic 3 (Supertone, OpenRAIL-M) reading translations aloud in the app.
/// The ~400 MB model is downloaded once from Hugging Face (pinned revision) into Application Support and runs in
/// the app's own process on ONNX Runtime's CPU provider (it used Core ML on the GPU before). It is loaded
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
    @AppStorage("naturalVoiceName") var voice = "M5"

    /// the model's own ten speakers (downloaded with it)
    static let builtInVoices: [(id: String, name: String)] = (1...5).map { ("F\($0)", String(format: "Female %d".localized, $0)) } + (1...5).map { ("M\($0)", String(format: "Male %d".localized, $0)) }
    /// every voice to pick: the model's ten, then the ones the user added (CustomVoices)
    static var voices: [(id: String, name: String)] {
        builtInVoices + CustomVoices.stored().map { ($0.id, $0.name) }
    }
    /// Supertone/supertonic-3 at the commit tested; files can't change under the app.
    private static let revision = "3cadd1ee6394adea1bd021217a0e650ede09a323"
    /// Each file with its SHA-256 at that revision (checked after download: DownloadIntegrity).
    private static let modelFiles: [(path: String, mb: Double, sha256: String)] = [
        ("onnx/tts.json", 0.01, "42078d3aef1cd43ab43021f3c54f47d2d75ceb4e75f627f118890128b06a0d09"),
        ("onnx/unicode_indexer.json", 0.3, "9bf7346e43883a81f8645c81224f786d43c5b57f3641f6e7671a7d6c493cb24f"),
        ("onnx/duration_predictor.onnx", 3.7, "c3eb91414d5ff8a7a239b7fe9e34e7e2bf8a8140d8375ffb14718b1c639325db"),
        ("onnx/text_encoder.onnx", 36.4, "c7befd5ea8c3119769e8a6c1486c4edc6a3bc8365c67621c881bbb774b9902ff"),
        ("onnx/vector_estimator.onnx", 256.5, "883ac868ea0275ef0e991524dc64f16b3c0376efd7c320af6b53f5b780d7c61c"),
        ("onnx/vocoder.onnx", 101.4, "085de76dd8e8d5836d6ca66826601f615939218f90e519f70ee8a36ed2a4c4ba"),
    ] + builtInVoices.map { ("voice_styles/\($0.id).json", 0.05, styleHashes[$0.id]!) }
    private static let styleHashes: [String: String] = [
        "F1": "bbdec6ee00231c2c742ad05483df5334cab3b52fda3ba38e6a07059c4563dbc2",
        "F2": "7c722c6a72707b1a77f035d67f0d1351ba187738e06f7683e8c72b1df3477fc6",
        "F3": "12f6ef2573baa2defa1128069cb59f203e3ab67c92af77b42df8a0e3a2f7c6ab",
        "F4": "c2fa764c1225a76dfc3e2c73e8aa4f70d9ee48793860eb34c295fff01c2e032b",
        "F5": "45966e73316415626cf41a7d1c6f3b4c70dbc1ba2bee5c1978ef0ce33244fc8d",
        "M1": "e35604687f5d23694b8e91593a93eec0e4eca6c0b02bb8ed69139ab2ea6b0a5b",
        "M2": "b76cbf62bac707c710cf0ae5aba5e31eea1a6339a9734bfae33ab98499534a50",
        "M3": "ea1ac35ccb91b0d7ecad533a2fbd0eec10c91513d8951e3b25fbba99954e159b",
        "M4": "ca8eefad4fcd989c9379032ff3e50738adc547eeb5e221b82593a6d7b3bac303",
        "M5": "dd22b92740314321f8ae11c5e87f8dd60d060f15dd3a632b5adf77f471f77af2"
    ]
    static let downloadMB = Int(modelFiles.reduce(0) { $0 + $1.mb }.rounded())

    nonisolated static var dir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("supertonic3", isDirectory: true)
    }
    /// Core ML's compiled models (rebuilt if the system clears caches)
    /// Bytes the natural voice takes on this iPhone: the model (~400 MB; on the CPU there are no compiled GPU copies).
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
    /// the Ukrainian voice (HolosTTS), built on first use; queue only
    nonisolated(unsafe) private var holos: HolosEngine?
    /// the English voice (Kokoro), built on first use; queue only
    nonisolated(unsafe) private var kokoro: KokoroTTS?
    /// stress marks for Ukrainian read by this voice (dictionary + tinyAccent; tinyAccent alone until the dictionary is here)
    nonisolated(unsafe) private var stressor: UkrainianStress?
    private var loading = false
    /// bumps on every speak/stop: a stale result is dropped (read from the synthesis queue too, without the main thread)
    private let requests = RequestCounter()
    // made again when iOS's audio service restarts (mediaServicesWereReset)
    private var audioEngine = AVAudioEngine()
    private var playerNode = AVAudioPlayerNode()
    /// faster playback without the chipmunk voice (time-stretched, pitch kept)
    private var timePitch = AVAudioUnitTimePitch()

    /// 1 = normal, up to 2; applies to what is playing now too.
    func setSpeed(_ speed: Float) { timePitch.rate = speed }
    private var engineFormat: AVAudioFormat?

    override private init() {
        super.init()
        status = Self.isInstalled ? .installed : .notInstalled
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.mediaServicesWereReset() } }
    }

    /// iOS's audio service restarted: the engine and its nodes are orphaned. New ones (at the same speed), connected
    /// on the next line. An article being read pauses (Play goes on from that line) rather than skipping ahead.
    func mediaServicesWereReset() {
        NowPlaying.shared.model?.session?.pause()
        if Speaker.shared.phase != .idle { Speaker.shared.stop() }
        stop()
        audioEngine.stop()
        let rate = timePitch.rate
        audioEngine = AVAudioEngine()
        playerNode = AVAudioPlayerNode()
        timePitch = AVAudioUnitTimePitch()
        timePitch.rate = rate
        engineFormat = nil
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
                        try await Self.fetch(url, to: dest, sha256: file.sha256) { fraction in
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
                // the Ukrainian stress dictionary comes with it (shared with HolosTTS); a failure here only
                // means Ukrainian is read without stress marks
                try? await StressDictionary.ensure()
                status = .installed
                preload()
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
    }

    /// One file with progress; written atomically so a cut-off download never looks installed.
    /// Downloads a file to dest, only if its SHA-256 is the expected one (else nothing is kept, and it throws).
    static func fetch(_ url: URL, to dest: URL, sha256: String, progress: @escaping @MainActor (Double) -> Void) async throws {
        try NetworkPolicy.check(url, for: .modelDownload)
        let (tmp, response): (URL, URLResponse) = try await withCheckedThrowingContinuation { cont in
            let task = NetworkPolicy.session(for: .modelDownload).downloadTask(with: url) { tmp, response, error in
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
            try? FileManager.default.removeItem(at: tmp)
            throw URLError(.badServerResponse)
        }
        try await DownloadIntegrity.verify(tmp, sha256: sha256, name: url.lastPathComponent)
        try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        _ = try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tmp, to: dest)
    }

    func delete() {
        stop()
        unload()
        try? FileManager.default.removeItem(at: Self.dir)
        try? FileManager.default.removeItem(at: Self.cacheDir)
        // the stress dictionary goes too, unless the Ukrainian voice still needs it
        if HolosVoice.shared.status != .installed { StressDictionary.delete() }
        queue.async { self.stressor = nil }
        status = .notInstalled
        CustomVoices.shared.reload()  // the added voices lived in its folder
        if !Self.builtInVoices.contains(where: { $0.id == voice }) { voice = "M5" }
    }

    // MARK: speaking

    /// false: not available, the caller falls back to Apple's voice.
    /// In order: the enhanced voice for the language (Holos for Ukrainian, Kokoro for English), else the natural
    /// voice, else (false) Apple's; an enhanced voice that fails to load falls back the same way (fallBack).
    /// Sentence by sentence: the first one plays while the rest are synthesized, so speech starts after one
    /// sentence's synthesis rather than the whole text's.
    func speak(_ text: String, lang: String) -> Bool {
        // Ukrainian goes to HolosTTS when it's installed and on (whether or not this voice is)
        if lang == "uk", HolosVoice.shared.usable { return speakHolos(text) }
        // English goes to Kokoro the same way
        if lang == "en", KokoroVoice.shared.usable { return speakKokoro(text) }
        return speakNatural(text, lang: lang)
    }

    /// An enhanced voice couldn't speak (its model failed to load or to run): the natural voice, else Apple's.
    private func fallBack(_ text: String, lang: String) {
        if !speakNatural(text, lang: lang) { Speaker.shared.speakSystem(text, lang: lang) }
    }

    /// The natural voice (Supertonic), in any of its languages. false: not installed, off, or not its language.
    private func speakNatural(_ text: String, lang: String) -> Bool {
        guard ready, Supertonic.languages.contains(lang) else { return false }
        preload()
        let mine = requests.next(), voice = self.voice
        let key = Self.preparedKey("st", voice, lang, text)
        queue.async { [weak self] in
            guard let self else { return }
            // generated ahead (the player prepares the next paragraph while this one is read): play it at once
            if self.playPrepared(key, request: mine) { return }
            // Ukrainian with stress marks (names and new words read better with them); plain until the
            // dictionary has arrived
            let original = text
            var text = text
            if lang == "uk", let stressed = self.stressed(text) { text = stressed }
            // short pieces: the model's memory grows steeply with length (120 characters peaked at ~1 GB on an iPhone)
            let pieces = Supertonic.chunks(text, maxLen: Self.supertonicMaxLength)
            // runs after loading (same queue)
            guard let tts = self.tts else {
                DispatchQueue.main.async { if self.requests.isCurrent(mine) { Speaker.shared.speakSystem(original, lang: lang) } }
                return
            }
            var first = true
            defer {
                // every sentence handed to the player: playback ends when the queue drains
                DispatchQueue.main.async { if self.requests.isCurrent(mine) { self.allQueued = true; self.finishIfDrained() } }
            }
            for piece in pieces.isEmpty ? [text] : pieces {
                // stopped or replaced meanwhile: don't synthesize the rest
                if !self.requests.isCurrent(mine) { return }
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
                    guard self.requests.isCurrent(mine) else { return }
                    switch result {
                    case .success(let samples):
                        #if DEBUG
                        Self.log("synth \(Int(Date().timeIntervalSince(t0) * 1000)) ms for \(samples.count * 1000 / tts.sampleRate) ms of audio")
                        #endif
                        self.enqueue(samples, sampleRate: tts.sampleRate, restart: isFirst)
                    case .failure(let error):
                        NSLog("Hovir natural voice: %@", error.localizedDescription)
                        if isFirst { Speaker.shared.speakSystem(original, lang: lang) }
                    }
                }
            }
        }
        return true
    }

    /// The models run on the CPU (the app is reading in the background, where iOS refuses GPU work).
    /// Always on the CPU. Measured on an iPhone 16 Pro (a long article, 300-character pieces): ~2.8 GB left, no
    /// memory warnings, 3x faster than real time, loads in ~1.2 s; on the GPU memory grew so steeply with length
    /// that pieces had to stay under ~120 characters (cut mid-sentence), and iOS refuses GPU work in the background.
    private(set) var onCPU = true

    /// Moves the voice to the CPU (on: reading on with the screen locked) or back to the GPU. The models are
    /// swapped on the voice's own queue, so lines already asked for wait for the new ones instead of failing.
    func useCPU(_ on: Bool) {
        // the voice is on the CPU all the time now: nothing to move (kept for callers)
        guard Self.gpuAllowed, on != onCPU, status == .installed, enabled else { return }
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

    /// the Core ML GPU placement, no longer used (see onCPU)
    private static let gpuAllowed = false

    /// Characters per piece for Supertonic: whole sentences up to 500 (on the CPU memory hardly grows with length:
    /// 300-character pieces left ~2.8 GB free on an iPhone 16 Pro;
    /// on the GPU a 250-character sentence took ~1.5 GB and got the app killed). DEBUG: HOVIR_TTS_MAXLEN overrides it.
    static var supertonicMaxLength: Int {
        #if DEBUG
        if let v = ProcessInfo.processInfo.environment["HOVIR_TTS_MAXLEN"].flatMap(Int.init) { return v }
        #endif
        return 500
    }

    /// Ukrainian text with stress marks, the user's own readings (Settings › Voice › Pronunciation) in it. On `queue`.
    private func stressed(_ text: String) -> String? {
        if stressor == nil || (stressor?.hasDictionary == false && StressDictionary.isInstalled) {
            stressor = try? UkrainianStress(dictionary: StressDictionary.isInstalled ? StressDictionary.url : nil)
        }
        let own = Pronunciations.apply(text)
        return stressor?.apply(own) ?? own
    }

    /// Ukrainian through HolosTTS, sentence by sentence into the same player (speed, background playback and
    /// the Lock Screen work the same). On the CPU only: no GPU, so it also reads with the screen locked.
    private func speakHolos(_ text: String) -> Bool {
        let mine = requests.next()
        let voice = HolosVoice.vector(HolosVoice.shared.voice)
        // whole sentences (up to 350 characters), so each is voiced with its own intonation, not cut at a comma;
        // the model takes up to 25 s at once, and a piece too long for it is halved (holosAudio)
        let pieces = Supertonic.chunks(text, maxLen: 350)
        let key = Self.preparedKey("holos", HolosVoice.shared.voice, "uk", text)
        queue.async { [weak self] in
            guard let self else { return }
            if self.playPrepared(key, request: mine) { return }
            if self.holos == nil {
                if !Self.roomForBoth(loadingMB: Self.holosMB) { self.kokoro = nil }  // the other kept only with room to spare
                DispatchQueue.main.async { HolosVoice.shared.loading = true }
                defer { DispatchQueue.main.async { HolosVoice.shared.loading = false } }
                do { self.holos = try HolosEngine(dir: HolosVoice.dir) } catch {
                    NSLog("Hovir HolosTTS: %@", error.localizedDescription)
                    DispatchQueue.main.async { if self.requests.isCurrent(mine) { self.fallBack(text, lang: "uk") } }
                    return
                }
            }
            guard let holos = self.holos else { return }
            var first = true
            defer { DispatchQueue.main.async { if self.requests.isCurrent(mine) { self.allQueued = true; self.finishIfDrained() } } }
            for piece in pieces.isEmpty ? [text] : pieces {
                if !self.requests.isCurrent(mine) { return }
                #if DEBUG
                let t0 = Date()
                #endif
                let result = Result { try Self.holosAudio(holos, piece, voice: voice) }
                #if DEBUG
                if case .success(let a) = result {
                    Self.log("holos synth \(Int(Date().timeIntervalSince(t0) * 1000)) ms for \(a.count * 1000 / holos.tts.sampleRate) ms of audio")
                }
                #endif
                let isFirst = first
                first = false
                DispatchQueue.main.async {
                    guard self.requests.isCurrent(mine) else { return }
                    switch result {
                    case .success(let samples) where !samples.isEmpty:
                        self.enqueue(samples, sampleRate: holos.tts.sampleRate, restart: isFirst)
                    case .success: break
                    case .failure(let error):
                        NSLog("Hovir HolosTTS: %@", error.localizedDescription)
                        if isFirst { self.fallBack(text, lang: "uk") }
                    }
                }
            }
        }
        return true
    }

    /// A piece's audio; a piece longer than the model's 25 s is cut in two (at a comma where possible) and both
    /// halves voiced, rather than lost. On `queue`.
    nonisolated private static func holosAudio(_ holos: HolosEngine, _ piece: String, voice: [Float]) throws -> [Float] {
        do {
            return try holos.synthesize(piece, voice: voice)
        } catch {
            let halves = Supertonic.chunks(piece, maxLen: max(40, piece.count / 2 + 1))
            guard halves.count > 1 else { throw error }
            return try halves.flatMap { try holosAudio(holos, $0, voice: voice) }
        }
    }

    /// English through Kokoro, sentence by sentence into the same player. On the CPU only, like HolosTTS.
    private func speakKokoro(_ text: String) -> Bool {
        let mine = requests.next(), voice = KokoroVoice.shared.voice
        let pieces = Self.kokoroPieces(text)
        let key = Self.preparedKey("kokoro", voice, "en", text)
        queue.async { [weak self] in
            guard let self else { return }
            if self.playPrepared(key, request: mine) { return }
            guard let kokoro = self.loadKokoro() else {
                DispatchQueue.main.async { if self.requests.isCurrent(mine) { self.fallBack(text, lang: "en") } }
                return
            }
            var first = true
            defer { DispatchQueue.main.async { if self.requests.isCurrent(mine) { self.allQueued = true; self.finishIfDrained() } } }
            for piece in pieces {
                if !self.requests.isCurrent(mine) { return }
                #if DEBUG
                let t0 = Date()
                #endif
                let result = Result { try kokoro.synthesize(piece, voice: voice) }
                #if DEBUG
                if case .success(let a) = result {
                    Self.log("kokoro synth \(Int(Date().timeIntervalSince(t0) * 1000)) ms for \(a.count * 1000 / kokoro.sampleRate) ms of audio")
                }
                #endif
                let isFirst = first
                first = false
                DispatchQueue.main.async {
                    guard self.requests.isCurrent(mine) else { return }
                    switch result {
                    case .success(let samples) where !samples.isEmpty:
                        self.enqueue(samples, sampleRate: kokoro.sampleRate, restart: isFirst)
                    case .success: break
                    case .failure(let error):
                        NSLog("Hovir Kokoro: %@", error.localizedDescription)
                        if isFirst { self.fallBack(text, lang: "en") }
                    }
                }
            }
        }
        return true
    }

    /// The first sentence alone, then a few together (KokoroText.textPieces).
    nonisolated private static func kokoroPieces(_ text: String) -> [String] { KokoroText.textPieces(text) }

    /// Kokoro in memory, loaded on first use. On `queue`.
    /// what each enhanced voice takes in memory, about
    static let holosMB = 550, kokoroMB = 650

    /// Whether the other enhanced voice can stay in memory while this one loads: it fits with 600 MB to spare
    /// under what iOS still allows the app. Both kept, a Ukrainian ⇄ English conversation never waits for a voice to
    /// load again; short of room, the other goes first (iOS ends the app past its limit). MemoryRelief lets go of
    /// both on a memory warning.
    nonisolated static func keepsBoth(availableMB: Int, loadingMB: Int) -> Bool { availableMB >= loadingMB + 600 }

    nonisolated private static func roomForBoth(loadingMB: Int) -> Bool {
        let ok = keepsBoth(availableMB: Int(os_proc_available_memory() / 1_048_576), loadingMB: loadingMB)
        #if DEBUG
        log("room for both voices: \(ok) (\(os_proc_available_memory() / 1_048_576) MB left)")
        #endif
        return ok
    }

    private func loadKokoro() -> KokoroTTS? {
        if kokoro == nil {
            DispatchQueue.main.async { KokoroVoice.shared.loading = true }
            defer { DispatchQueue.main.async { KokoroVoice.shared.loading = false } }
            #if DEBUG
            let t0 = Date()
            #endif
            if !Self.roomForBoth(loadingMB: Self.kokoroMB) { holos = nil }  // the other kept only with room to spare
            do { kokoro = try KokoroTTS(dir: KokoroVoice.dir) } catch {
                NSLog("Hovir Kokoro: %@", error.localizedDescription)
                return nil
            }
            #if DEBUG
            Self.log("kokoro loaded in \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
            #endif
        }
        return kokoro
    }

    // MARK: prepared ahead

    /// Audio generated ahead of time (ReadingSession asks for the next paragraph while one is read), by key:
    /// engine, voice, language and text. A few at most. Queue only.
    nonisolated(unsafe) private var prepared: [String: Ahead] = [:]
    nonisolated(unsafe) private var preparedOrder: [String] = []
    /// The line being read while its audio is still being made: it has the queue to itself. Lines made ahead for
    /// later wait (`parked`) until it's done or stopped; sharing the CPU with them, it fell behind the player and
    /// the reading went silent while its clock ran on.
    nonisolated(unsafe) private var reading: Ahead?
    nonisolated(unsafe) private var parked: [() -> Void] = []

    /// `ahead` no longer needs the queue to itself: what was waiting carries on. Queue only.
    private func resumeParked(after ahead: Ahead? = nil) {
        if let ahead { guard reading === ahead else { return }; reading = nil }
        let waiting = parked
        parked = []
        for step in waiting { queue.async(execute: step) }
    }

    /// One line's audio being made ahead, piece by piece. Queue only.
    private final class Ahead {
        let rate: Int
        var pieces: [[Float]] = []
        var done = false
        /// the request reading it, once speak() has asked for it: pieces made after that go straight to the player
        var claimedBy: Int?
        /// pieces handed to the player so far
        var delivered = 0
        init(rate: Int) { self.rate = rate }
    }

    nonisolated private static func preparedKey(_ engine: String, _ voice: String, _ lang: String, _ text: String) -> String {
        // Ukrainian audio depends on the user's readings too (Settings › Voice › Pronunciation)
        "\(engine)|\(voice)|\(lang)|\(text)" + (lang == "uk" ? "|" + Pronunciations.stamp() : "")
    }

    /// Generates a line's audio in the background so speaking it later starts at once. It queues behind whatever is
    /// being generated now, so it never delays what's about to play. Same routing as speak().
    func prepare(_ text: String, lang: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if lang == "uk", HolosVoice.shared.usable {
            let key = Self.preparedKey("holos", HolosVoice.shared.voice, "uk", text)
            let voice = HolosVoice.vector(HolosVoice.shared.voice)
            queue.async { [weak self] in
                guard let self, self.prepared[key] == nil else { return }
                if self.holos == nil {
                    if !Self.roomForBoth(loadingMB: Self.holosMB) { self.kokoro = nil }
                    self.holos = try? HolosEngine(dir: HolosVoice.dir)
                }
                guard let holos = self.holos else { return }
                let pieces = Supertonic.chunks(text, maxLen: 350)
                self.generateAhead(key, rate: holos.tts.sampleRate, pieces: pieces.isEmpty ? [text] : pieces) {
                    try? Self.holosAudio(holos, $0, voice: voice)
                }
            }
            return
        }
        if lang == "en", KokoroVoice.shared.usable {
            let voice = KokoroVoice.shared.voice
            let key = Self.preparedKey("kokoro", voice, "en", text)
            queue.async { [weak self] in
                guard let self, self.prepared[key] == nil, let kokoro = self.loadKokoro() else { return }
                self.generateAhead(key, rate: kokoro.sampleRate, pieces: Self.kokoroPieces(text)) {
                    try? kokoro.synthesize($0, voice: voice)
                }
            }
            return
        }
        guard ["uk", "en"].contains(lang), ready else { return }
        let voice = self.voice
        let key = Self.preparedKey("st", voice, lang, text)
        queue.async { [weak self] in
            guard let self, self.prepared[key] == nil, let tts = self.tts else { return }
            var t = text
            if lang == "uk", let stressed = self.stressed(t) { t = stressed }
            let pieces = Supertonic.chunks(t, maxLen: Self.supertonicMaxLength)
            self.generateAhead(key, rate: tts.sampleRate, pieces: pieces.isEmpty ? [t] : pieces) {
                try? tts.synthesize($0, lang: lang, voice: voice)
            }
        }
    }

    /// Makes a line's pieces one at a time, each step its own block on the queue: a speak() asked for meanwhile runs
    /// between two pieces and plays what's made so far, the rest following as it's made, rather than waiting for
    /// the whole line (a long pause between paragraphs when the voice is only a little faster than real time).
    /// Stops when it's been pushed out unclaimed, or its reading was stopped. On `queue`.
    private func generateAhead(_ key: String, rate: Int, pieces: [String], make: @escaping (String) -> [Float]?) {
        let ahead = Ahead(rate: rate)
        prepared[key] = ahead
        preparedOrder.removeAll { $0 == key }
        preparedOrder.append(key)
        while preparedOrder.count > 3 { prepared[preparedOrder.removeFirst()] = nil }
        #if DEBUG
        let t0 = Date()
        #endif
        func step(_ k: Int) {
            if let reader = ahead.claimedBy {
                if !requests.isCurrent(reader) { resumeParked(after: ahead); return }
            } else {
                if prepared[key] !== ahead { return }
                // a line being read comes first
                if let other = reading, other !== ahead { parked.append { step(k) }; return }
            }
            guard k < pieces.count else {
                ahead.done = true
                resumeParked(after: ahead)
                #if DEBUG
                Self.log("prepared ahead: \(ahead.pieces.reduce(0) { $0 + $1.count } * 1000 / rate) ms of audio in \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
                #endif
                if let reader = ahead.claimedBy {
                    DispatchQueue.main.async {
                        guard self.requests.isCurrent(reader) else { return }
                        self.allQueued = true
                        self.finishIfDrained()
                    }
                }
                return
            }
            if let audio = make(pieces[k]), !audio.isEmpty {
                ahead.pieces.append(audio)
                if let reader = ahead.claimedBy {
                    let first = ahead.delivered == 0
                    ahead.delivered += 1
                    DispatchQueue.main.async {
                        guard self.requests.isCurrent(reader) else { return }
                        self.enqueue(audio, sampleRate: rate, restart: first)
                    }
                }
            }
            queue.async { step(k + 1) }
        }
        step(0)
    }

    /// Plays the audio prepared for this key, if any: what's made so far at once, the rest as it comes (and forgets
    /// it). On `queue`.
    private func playPrepared(_ key: String, request mine: Int) -> Bool {
        guard let ahead = prepared[key] else { return false }
        // made in full, and none of it came out: say it the usual way
        if ahead.done && ahead.pieces.isEmpty { prepared[key] = nil; return false }
        prepared[key] = nil
        preparedOrder.removeAll { $0 == key }
        ahead.claimedBy = mine
        let ready = ahead.pieces, done = ahead.done
        ahead.delivered = ready.count
        if !done {
            // it has the queue now (its own next step may be among the waiting ones)
            reading = ahead
            resumeParked()
        }
        DispatchQueue.main.async {
            guard self.requests.isCurrent(mine) else { return }
            for (n, samples) in ready.enumerated() { self.enqueue(samples, sampleRate: ahead.rate, restart: n == 0) }
            if done {
                self.allQueued = true
                self.finishIfDrained()
            }
        }
        #if DEBUG
        Self.log("played prepared audio: \(ready.count) pieces ready\(done ? "" : ", the rest on its way")")
        #endif
        return true
    }

    /// Memory is short and nothing is being read (MemoryRelief): the voices' models, the stress dictionary and the
    /// audio prepared ahead go; the next line read loads what it needs again. Not while the natural voice is loading:
    /// its load would finish afterwards and mark an engine ready that's gone.
    func releaseMemory() {
        guard !loading else { return }
        if engine == .ready { unload() }
        queue.async {
            self.holos = nil
            self.kokoro = nil
            self.stressor = nil
            self.prepared = [:]
            self.preparedOrder = []
            self.reading = nil
            self.parked = []
        }
    }

    /// Kokoro out of memory (deleted, or switched off).
    func dropKokoro() {
        requests.next()
        queue.async { self.kokoro = nil }
    }

    /// HolosTTS out of memory (deleted, or switched off).
    func dropHolos() {
        requests.next()
        queue.async { self.holos = nil }
    }

    /// Loads the model and warms it up (Core ML compiles on first use), off the main thread.
    func preload() {
        // installed before the stress dictionary came with it: fetch it once, in the background
        if status == .installed, !StressDictionary.isInstalled { Task { try? await StressDictionary.ensure() } }
        guard status == .installed, enabled, !loading, engine != .ready else { return }
        if case .failed = engine { return }
        // the Core ML copies compiled for the GPU (~700 MB) aren't used on the CPU: free the space once
        if onCPU { DispatchQueue.global(qos: .utility).async { try? FileManager.default.removeItem(at: Self.cacheDir) } }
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
        requests.next()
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
        requests.next()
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
            #if DEBUG
            AudioSessionLog.note("natural voice: active")
            #endif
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
        #if DEBUG
        Self.log("enqueue \(samples.count * 1000 / sampleRate) ms restart=\(restart) request=\(requests.current) pending=\(pending)")
        #endif
        if restart { playerNode.stop(); pending = 0; allQueued = false }
        if !audioEngine.isRunning { try? audioEngine.start() }
        pending += 1
        let mine = requests.current
        playerNode.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.requests.isCurrent(mine) else { return }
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

    nonisolated private static func log(_ s: String) {
        #if DEBUG
        FileHandle.standardError.write(Data("HovirTTS \(s)\n".utf8))
        #endif
    }
}
