import Foundation

/// The stress of a word the dictionary doesn't know (surnames, names, new words), predicted by a small neural
/// model: ukrainian-accentor (egorsmkv, MIT; https://github.com/egorsmkv/ukrainian-accentor), its "lite"
/// character LSTM exported to ONNX (1.2 MB, bundled). The same step the Python pipeline takes after the
/// dictionary. Not thread-safe: use from one queue.
final class UkrainianAccentor {
    private let session: HVOnnxSession
    private let vocab: [String: Int64]
    private let oov: Int64
    private let maxLength: Int

    init(model: URL, vocabulary: URL) throws {
        session = try HVOnnxSession(path: model.path, format: nil, cacheDir: nil)
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: vocabulary)) as? [String: Any]
        guard let v = json?["vocab"] as? [String: Int], let o = json?["oov"] as? Int, let m = json?["maxLength"] as? Int else {
            throw HolosTTS.Failure(message: "accentor vocabulary unreadable")
        }
        vocab = v.mapValues(Int64.init)
        oov = Int64(o)
        maxLength = m
    }

    /// The one in the app bundle.
    static func bundled() throws -> UkrainianAccentor {
        guard let model = Bundle.main.url(forResource: "uk-accentor", withExtension: "onnx"),
              let vocabulary = Bundle.main.url(forResource: "uk-accentor", withExtension: "json") else {
            throw HolosTTS.Failure(message: "accentor model missing from the app")
        }
        return try UkrainianAccentor(model: model, vocabulary: vocabulary)
    }

    /// Of the dictionary's accepted stress positions (a position: the stress mark goes before that code point),
    /// the one the model finds likeliest.
    func likeliest(_ word: String, among positions: [Int]) -> Int? {
        guard let probs = probabilities(word) else { return positions.first }
        return positions.max { a, b in
            (a > 0 && a <= probs.count ? probs[a - 1] : -1) < (b > 0 && b <= probs.count ? probs[b - 1] : -1)
        }
    }

    /// The code-point index of the stressed letter (the stress mark goes right after it).
    func stressedIndex(_ word: String) -> Int? {
        guard let values = probabilities(word) else { return nil }
        return values.indices.max { values[$0] < values[$1] }
    }

    private func probabilities(_ word: String) -> [Float]? {
        // lowercased letters -> ids (unknown: the OOV id), padded with 0 to the model's fixed length
        var ids = word.lowercased().unicodeScalars.prefix(maxLength).map { vocab[String($0)] ?? oov }
        ids += Array(repeating: 0, count: maxLength - ids.count)
        let input = HVTensor.int64s(ids.withUnsafeBufferPointer { Data(buffer: $0) }, shape: [1, NSNumber(value: maxLength)])
        guard let out = try? session.run(["chars": input], outputs: ["probs"]), let probs = out["probs"] else { return nil }
        return probs.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }
}
