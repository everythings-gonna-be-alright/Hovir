import SwiftUI

/// The optional Ukrainian voice (beta): HolosTTS, downloaded on request (~550 MB) and used for Ukrainian
/// instead of the natural voice. English keeps the natural voice (or Apple's).
///
/// - Model: patriotyk/HolosTTS, full-precision (FP32) ONNX bundle, MIT (pinned revision).
/// - Stress: the dictionary (StressDictionary, shared with the natural voice, downloaded with either), then
///   tinyAccent (in the app): UkrainianStress.
/// - Voices: blends of three preset speakers each (Resources/holos_voices.json), as the model's author advises
///   for use beyond research: the presets were recorded without their owners' consent, a blend is nobody's.
@MainActor
final class HolosVoice: ObservableObject {
    static let shared = HolosVoice()

    enum Status: Equatable { case notInstalled, downloading(Double), installed, failed(String) }

    @Published private(set) var status: Status = .notInstalled
    /// the model is being loaded into memory (the first Ukrainian line after launch): the player says so
    @Published var loading = false
    /// use it for Ukrainian when installed
    @AppStorage("holosOn") var enabled = true
    /// "female" / "male": which blend
    @AppStorage("holosVoice") var voice = "male"

    static let voices: [(id: String, name: String)] = [("female", "Female".localized), ("male", "Male".localized)]

    static let revision = "5d40fbaa99e55ebd3359a161bc86728ffdbd5c5f"
    static let downloadMB = 550
    /// which model files are installed: the full-precision ones (FP32) sound cleaner than the INT8 ones the
    /// first version used; an INT8 install is offered the update
    static let variant = "fp32"
    private static var variantMarker: URL { dir.appendingPathComponent("variant") }

    /// (remote URL, local file name, share of the download, SHA-256 at that revision: checked after download)
    private static var files: [(URL, String, Double, String)] {
        let model = "https://huggingface.co/patriotyk/HolosTTS/resolve/\(revision)/onnx/"
        return [
            (URL(string: model + "holos_onnx.json")!, "holos_onnx.json", 0.001,
             "d83ca98a93515eef8bb85276bf5ae7710f07f6da39b87be3e6fedbfca4476919"),
            (URL(string: model + "encoder.onnx")!, "encoder.onnx", 0.49,
             "948e4ebcc0fac1c8a31f5804d65459275a841cffff78e75d11b4fb14ae183060"),
            (URL(string: model + "prosody.onnx")!, "prosody.onnx", 0.125,
             "ac5ca06e46b4e4c44670ecb94744e4f5d4214931bfb070b1c63e9f50dbe5e901"),
            (URL(string: model + "decoder.onnx")!, "decoder.onnx", 0.384,
             "8de4592bea18d15398a949a60ea794c3affec31845623179f5245d48e301c800"),
        ]
    }

    nonisolated static var dir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HolosTTS", isDirectory: true)
    }

    /// Used for Ukrainian right now.
    var usable: Bool { status == .installed && enabled }

    private init() {
        let complete = Self.files.allSatisfy { FileManager.default.fileExists(atPath: Self.dir.appendingPathComponent($0.1).path) }
            && (try? String(contentsOf: Self.variantMarker, encoding: .utf8)) == Self.variant
        status = complete ? .installed : .notInstalled
        // an install from before the dictionary was shared keeps its copy in HolosTTS/: moved, not fetched again
        if complete { Task { try? await StressDictionary.ensure() } }
    }

    func download() {
        if case .downloading = status { return }
        status = .downloading(0)
        Task {
            do {
                var done = 0.0
                for (url, name, share, sha256) in Self.files {
                    let base = done
                    try await NaturalVoice.fetch(url, to: Self.dir.appendingPathComponent(name), sha256: sha256) { [weak self] p in
                        self?.status = .downloading(min(base + share * p, 0.99))
                    }
                    done += share
                }
                try await StressDictionary.ensure()
                try Self.variant.write(to: Self.variantMarker, atomically: true, encoding: .utf8)
                // not in iCloud backups: it's downloaded again on request
                var dir = Self.dir
                var values = URLResourceValues(); values.isExcludedFromBackup = true
                try? dir.setResourceValues(values)
                status = .installed
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
    }

    #if DEBUG
    /// HOVIR_DOWNLOAD_VOICES=fail: the failed state (the download island, screenshots)
    func simulateFailure() { status = .failed("simulated") }
    #endif

    func delete() {
        NaturalVoice.shared.dropHolos()
        try? FileManager.default.removeItem(at: Self.dir)
        // the stress dictionary goes too, unless the natural voice still uses it
        if NaturalVoice.shared.status != .installed { StressDictionary.delete() }
        status = .notInstalled
    }

    nonisolated static func diskUsage() -> Int64 {
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return urls.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    /// The voice vector of a blend (bundled with the app).
    nonisolated static func vector(_ id: String) -> [Float] {
        guard let url = Bundle.main.url(forResource: "holos_voices", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let all = try? JSONSerialization.jsonObject(with: data) as? [String: [Double]],
              let v = all[id] ?? all["female"] else { return [] }
        return v.map(Float.init)
    }
}

/// HolosTTS and its text front end, together: Ukrainian text in, audio out. Built on the voice's own queue.
final class HolosEngine {
    let tts: HolosTTS
    private let stress: UkrainianStress

    init(dir: URL) throws {
        tts = try HolosTTS(bundle: dir)
        stress = try UkrainianStress(dictionary: StressDictionary.isInstalled ? StressDictionary.url : nil)
    }

    /// The user's own readings, numbers spelled out, English words in Ukrainian letters, stress marked,
    /// transcribed: what the model reads.
    func phonemes(_ text: String) -> String {
        let words = UkrainianNumbers.expand(Pronunciations.apply(text))
        return UkrainianIPA.transcribe(stress.apply(EnglishInUkrainian.apply(words, phonemes: englishPhonemes)))
    }

    /// misaki, the English voice's pronunciation (its dictionaries and fallback model are in the app), loaded
    /// the first time an English word comes; nil if it couldn't be (the word is then read letter by letter)
    private var english: EnglishG2P?
    private var englishTried = false
    private var englishSaid: [String: String] = [:]

    private func englishPhonemes(_ word: String) -> String {
        if let p = englishSaid[word] { return p }
        if !englishTried {
            englishTried = true
            english = try? EnglishG2P(british: false, dir: KokoroTTS.misakiDir)
        }
        let p = english?.phonemize(text: word).0 ?? ""
        englishSaid[word] = p
        return p
    }

    /// the model's own speaking rate (1.1 was tried and set back)
    static let speed: Float = 1.0

    func synthesize(_ text: String, voice: [Float]) throws -> [Float] {
        try tts.synthesize(phonemes(text), voice: voice, speed: Self.speed)
    }
}
