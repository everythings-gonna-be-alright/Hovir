import NaturalLanguage
import SwiftUI

/// The optional English voice (beta): Kokoro-82M, downloaded on request (~330 MB) and used for English instead of
/// the natural voice. Other languages keep theirs.
///
/// - Model: onnx-community/Kokoro-82M-v1.0-ONNX, fp32 (pinned revision; Apache-2.0, as the voices). Not its fp16
///   export: that one overflows into NaN (silence) for many sentences in some voices, here and in Python alike; on
///   the CPU fp16 was computed as fp32 anyway, so fp32 costs only the download.
/// - Pronunciation: misaki's dictionaries and fallback network, in the app (Resources/Misaki).
/// - Voices: seven American ones, the best-rated in Kokoro's list; each a 0.5 MB style table.
@MainActor
final class KokoroVoice: ObservableObject {
    static let shared = KokoroVoice()

    enum Status: Equatable { case notInstalled, downloading(Double), installed, failed(String) }

    @Published private(set) var status: Status = .notInstalled
    /// the model is being loaded into memory (the first English line after launch): the player says so
    @Published var loading = false
    /// use it for English when installed
    @AppStorage("kokoroOn") var enabled = true
    @AppStorage("kokoroVoice") var voice = "af_heart"

    static let voices: [(id: String, name: String)] = [
        ("af_heart", "Heart"), ("af_bella", "Bella"), ("af_nicole", "Nicole"), ("af_sarah", "Sarah"),
        ("am_michael", "Michael"), ("am_fenrir", "Fenrir"), ("am_puck", "Puck"),
    ]

    static let revision = "1939ad2a8e416c0acfeecc08a694d14ef25f2231"
    static let downloadMB = 330

    /// (path in the repository, local file name, share of the download, SHA-256 at that revision: checked after download)
    private static var files: [(String, String, Double, String)] {
        [
            ("tokenizer.json", "tokenizer.json", 0.001, "77a02c8e164413299b4b4c403b14f8e0e1c1b727db4d46a09d6327b861060a34"),
            ("onnx/model.onnx", KokoroTTS.model, 0.989, "8fbea51ea711f2af382e88c833d9e288c6dc82ce5e98421ea61c058ce21a34cb"),
        ] + voices.map { ("voices/\($0.id).bin", "voices/\($0.id).bin", 0.011 / Double(voices.count), voiceHashes[$0.id]!) }
    }
    private static let voiceHashes: [String: String] = [
        "af_heart": "d583ccff3cdca2f7fae535cb998ac07e9fcb90f09737b9a41fa2734ec44a8f0b",
        "af_bella": "f69d836209b78eb8c66e75e3cda491e26ea838a3674257e9d4e5703cbaf55c8b",
        "af_nicole": "cd2191ab31b914ed7b318416b0e4440fdf392ddad9106a060819aa600a64f59a",
        "af_sarah": "4409fbc125afabacc615d94db5398d847006a737b0247d6892b7a9a0007a2f0a",
        "am_michael": "1d1f21dd8da39c30705cd4c75d039d265e9bc4a2a93ed09bc9e1b1225eb95ba1",
        "am_fenrir": "c27989f741f7ee34d273a39d8a595cc0837d35f5ced9a29b7cc162614616df43",
        "am_puck": "fcf73c989033e9233e0b98713eca600c8c74dcc1614b37009d5450ff4a2274a0",
    ]

    nonisolated static var dir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Kokoro", isDirectory: true)
    }

    /// Used for English right now.
    var usable: Bool { status == .installed && enabled }

    private init() {
        // the fp16 model of earlier builds (silent for some sentences): gone, and the English voice offered again
        try? FileManager.default.removeItem(at: Self.dir.appendingPathComponent("model_fp16.onnx"))
        let complete = Self.files.allSatisfy { FileManager.default.fileExists(atPath: Self.dir.appendingPathComponent($0.1).path) }
        status = complete ? .installed : .notInstalled
    }

    func download() {
        if case .downloading = status { return }
        status = .downloading(0)
        Task {
            do {
                var done = 0.0
                for (path, name, share, sha256) in Self.files {
                    let dest = Self.dir.appendingPathComponent(name)
                    if !FileManager.default.fileExists(atPath: dest.path) {
                        let url = URL(string: "https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/\(Self.revision)/\(path)")!
                        let base = done
                        try await NaturalVoice.fetch(url, to: dest, sha256: sha256) { [weak self] p in
                            self?.status = .downloading(min(base + share * p, 0.99))
                        }
                    }
                    done += share
                }
                Self.requestTaggerModel()
                var dir = Self.dir
                var values = URLResourceValues(); values.isExcludedFromBackup = true  // downloaded again on request
                try? dir.setResourceValues(values)
                status = .installed
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
    }

    /// The part-of-speech tagger's English model, if this iPhone hasn't got it (misaki reads homographs and small
    /// words by it): Apple's own download, asked for with this one and not waited for (it never answers in the
    /// simulator, which has no such model).
    nonisolated static func requestTaggerModel() {
        guard !NLTagger.availableTagSchemes(for: .word, language: .english).contains(.lexicalClass) else { return }
        Task.detached(priority: .utility) { _ = try? await NLTagger.requestAssets(for: .english, tagScheme: .lexicalClass) }
    }

    func delete() {
        NaturalVoice.shared.dropKokoro()
        try? FileManager.default.removeItem(at: Self.dir)
        status = .notInstalled
    }

    nonisolated static func diskUsage() -> Int64 {
        guard let files = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in files {
            total += Int64((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
        }
        return total
    }
}
