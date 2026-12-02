import Foundation

/// Supertonic 3 text-to-speech (Supertone, OpenRAIL-M) on ONNX Runtime + Core ML (GPU), in the app's own process.
/// A Swift port of Supertone's web helper (github.com/supertone-inc/supertonic, web/helper.js, MIT): same text
/// normalization, duration predictor -> text encoder -> flow-matching steps -> vocoder.
/// Not thread-safe: use from one serial queue.
final class Supertonic {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static let languages: Set<String> = ["en", "ko", "ja", "ar", "bg", "cs", "da", "de", "el", "es", "et", "fi", "fr",
                                         "hi", "hr", "hu", "id", "it", "lt", "lv", "nl", "pl", "pt", "ro", "ru", "sk",
                                         "sl", "sv", "tr", "uk", "vi", "na"]

    let sampleRate: Int
    private let baseChunkSize: Int, chunkCompress: Int, latentDim: Int
    private let indexer: [Int64]
    private let durationPredictor, textEncoder, vectorEstimator, vocoder: HVOnnxSession
    private var styles: [String: (ttl: HVTensor, dp: HVTensor)] = [:]
    private let dir: URL
    /// where each model runs ("vector_estimator: MLProgram" / "…: CPU")
    let placement: [String]

    /// dir: the downloaded model (onnx/, voice_styles/). progress: (step, of) per model loaded.
    /// cpuOnly: ONNX Runtime on the CPU for every model, no Core ML/GPU. iOS refuses GPU work from an app in the
    /// background, so reading on with the screen locked needs this.
    init(dir: URL, cacheDir: URL, cpuOnly: Bool = false, progress: (Int, Int) -> Void) throws {
        self.dir = dir
        let onnx = dir.appendingPathComponent("onnx")
        let cfg = try JSONSerialization.jsonObject(with: Data(contentsOf: onnx.appendingPathComponent("tts.json"))) as? [String: Any]
        let ae = cfg?["ae"] as? [String: Any], ttl = cfg?["ttl"] as? [String: Any]
        guard let rate = ae?["sample_rate"] as? Int, let chunk = ae?["base_chunk_size"] as? Int,
              let compress = ttl?["chunk_compress_factor"] as? Int, let dim = ttl?["latent_dim"] as? Int else {
            throw Failure(message: "tts.json is not what the app expects")
        }
        sampleRate = rate; baseChunkSize = chunk; chunkCompress = compress; latentDim = dim
        let idx = try JSONSerialization.jsonObject(with: Data(contentsOf: onnx.appendingPathComponent("unicode_indexer.json"))) as? [NSNumber]
        indexer = (idx ?? []).map(\.int64Value)

        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        var placement: [String] = []
        /// Core ML on the GPU in the format that builds for this model; ORT's CPU only if neither does.
        func load(_ name: String, _ i: Int) throws -> HVOnnxSession {
            progress(i, 4)
            let path = onnx.appendingPathComponent("\(name).onnx").path
            if cpuOnly {
                let s = try HVOnnxSession(path: path, format: nil, cacheDir: nil)
                placement.append("\(name): CPU")
                return s
            }
            var last: Error?
            let formats = ["MLProgram", "NeuralNetwork"]
            // the format that worked for this model on this iPhone last time goes first (it rarely changes);
            // a failed format isn't tried again on every launch, which also left its half-built cache behind
            let remembered = UserDefaults.standard.string(forKey: "ttsFormat.\(name)")
            let order = remembered.map { r in [r] + formats.filter { $0 != r } } ?? formats
            for format in order {
                let dir = cacheDir.appendingPathComponent("\(name)-\(format)")
                do {
                    let s = try HVOnnxSession(path: path, format: format, cacheDir: dir.path)
                    placement.append("\(name): \(format)")
                    UserDefaults.standard.set(format, forKey: "ttsFormat.\(name)")
                    Self.pruneCache(dir)
                    // the other format's compiled copies are never used now: hundreds of MB
                    for other in formats where other != format {
                        try? FileManager.default.removeItem(at: cacheDir.appendingPathComponent("\(name)-\(other)"))
                    }
                    return s
                } catch {
                    last = error
                    Self.debugLog("\(name) \(format) failed: \(error.localizedDescription.prefix(160))")
                    // a failed build leaves 100-600 MB of partial output: drop it at once (leaked GBs before)
                    try? FileManager.default.removeItem(at: dir)
                }
            }
            if let s = try? HVOnnxSession(path: path, format: nil, cacheDir: nil) {
                placement.append("\(name): CPU")
                return s
            }
            throw last ?? Failure(message: "\(name) did not load")
        }
        durationPredictor = try load("duration_predictor", 0)
        textEncoder = try load("text_encoder", 1)
        vectorEstimator = try load("vector_estimator", 2)
        vocoder = try load("vocoder", 3)
        progress(4, 4)
        self.placement = placement
        Self.debugLog("placement: " + placement.joined(separator: ", "))
    }

    /// ONNX Runtime's Core ML cache keeps one compiled model per key, and the key includes the model's path,
    /// which changes with every app update (iOS moves the app's container). Left alone, each update adds another
    /// ~100 MB copy. Keep only the newest entry (the one just used) per model and format.
    private static func pruneCache(_ dir: URL) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]),
              entries.count > 1 else { return }
        func date(_ u: URL) -> Date {
            (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
        let newest = entries.max { date($0) < date($1) }
        for e in entries where e != newest { try? fm.removeItem(at: e) }
    }

    /// 44.1 kHz mono samples. steps: flow-matching steps (fewer = faster, slightly rougher).
    /// The model's own speaking rate (natural, unlike playing the audio faster): brisker than the reference
    /// 1.05, which sounded too slow
    static let defaultSpeed: Float = 1.15

    func synthesize(_ text: String, lang: String, voice: String, steps: Int = 8, speed: Float = Supertonic.defaultSpeed,
                    silence: Double = 0.3) throws -> [Float] {
        guard Self.languages.contains(lang) else { throw Failure(message: "unsupported language \(lang)") }
        let style = try self.style(voice)
        var out: [Float] = []
        // the caller already hands over whole sentences (NaturalVoice.supertonicMaxLength); this only splits
        // what's longer still, so a sentence isn't cut here with a 0.3 s silence in it
        for chunk in Self.chunks(text, maxLen: lang == "ko" || lang == "ja" ? 120 : 500) {
            if !out.isEmpty { out += [Float](repeating: 0, count: Int(silence * Double(sampleRate))) }
            out += try infer(chunk, lang: lang, style: style, steps: steps, speed: speed)
        }
        return out
    }

    // MARK: inference

    private func infer(_ text: String, lang: String, style: (ttl: HVTensor, dp: HVTensor), steps: Int, speed: Float) throws -> [Float] {
        let ids = encode(Self.preprocess(text, lang: lang))
        let len = ids.count
        let textIds = HVTensor.int64s(ids.withUnsafeBufferPointer { Data(buffer: $0) }, shape: [1, len as NSNumber])
        let textMask = Self.floats([Float](repeating: 1, count: len), [1, 1, len])

        let dp = try run(durationPredictor, ["text_ids": textIds, "style_dp": style.dp, "text_mask": textMask], "duration")
        let duration = Self.array(dp)[0] / speed

        let textEmb = try run(textEncoder, ["text_ids": textIds, "style_ttl": style.ttl, "text_mask": textMask], "text_emb")

        // noisy latent (Box-Muller), masked to the predicted length
        let wavLen = Int(duration * Float(sampleRate))
        let chunkSize = baseChunkSize * chunkCompress
        let latentLen = (wavLen + chunkSize - 1) / chunkSize
        let dim = latentDim * chunkCompress
        var xt = [Float](repeating: 0, count: dim * latentLen)
        for i in xt.indices {
            let u1 = max(0.0001, Float.random(in: 0..<1)), u2 = Float.random(in: 0..<1)
            xt[i] = (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
        }
        let latentMask = Self.floats([Float](repeating: 1, count: latentLen), [1, 1, latentLen])
        let total = Self.floats([Float(steps)], [1])

        var latent = Self.floats(xt, [1, dim, latentLen])
        for step in 0..<steps {
            latent = try run(vectorEstimator, [
                "noisy_latent": latent, "text_emb": textEmb, "style_ttl": style.ttl, "latent_mask": latentMask,
                "text_mask": textMask, "current_step": Self.floats([Float(step)], [1]), "total_step": total,
            ], "denoised_latent")
        }
        let wav = Self.array(try run(vocoder, ["latent": latent], "wav_tts"))
        return Array(wav.prefix(min(wav.count, wavLen)))
    }

        private func run(_ s: HVOnnxSession, _ inputs: [String: HVTensor], _ output: String) throws -> HVTensor {
        guard let t = try s.run(inputs, outputs: [output])[output] else { throw Failure(message: "no \(output)") }
        return t
    }

    private func style(_ voice: String) throws -> (ttl: HVTensor, dp: HVTensor) {
        if let s = styles[voice] { return s }
        let url = dir.appendingPathComponent("voice_styles/\(voice).json")
        guard let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] else {
            throw Failure(message: "voice \(voice) unreadable")
        }
        func tensor(_ key: String) throws -> HVTensor {
            guard let o = json[key] as? [String: Any], let dims = o["dims"] as? [NSNumber], let data = o["data"] else {
                throw Failure(message: "voice \(voice): no \(key)")
            }
            var flat: [Float] = []
            func walk(_ v: Any) {
                if let a = v as? [Any] { a.forEach(walk) } else if let n = v as? NSNumber { flat.append(n.floatValue) }
            }
            walk(data)
            return Self.floats(flat, dims.map(\.intValue))
        }
        let s = (try tensor("style_ttl"), try tensor("style_dp"))
        styles[voice] = s
        return s
    }

    private func encode(_ text: String) -> [Int64] {
        text.unicodeScalars.map { Int($0.value) < indexer.count ? indexer[Int($0.value)] : -1 }
    }

    // MARK: text (as helper.js)

    static func preprocess(_ input: String, lang: String) -> String {
        var text = input.decomposedStringWithCompatibilityMapping  // NFKD
        text = text.unicodeScalars.filter { s in
            let v = s.value
            let emoji = (0x1F600...0x1F64F).contains(v) || (0x1F300...0x1F5FF).contains(v) || (0x1F680...0x1F6FF).contains(v)
                || (0x1F700...0x1FAFF).contains(v) || (0x2600...0x27BF).contains(v) || (0x1F1E6...0x1F1FF).contains(v)
            return !emoji
        }.reduce(into: "") { $0.unicodeScalars.append($1) }
        let replacements: [(String, String)] = [
            ("–", "-"), ("‑", "-"), ("—", "-"), ("_", " "), ("\u{201C}", "\""), ("\u{201D}", "\""),
            ("\u{2018}", "'"), ("\u{2019}", "'"), ("´", "'"), ("`", "'"), ("[", " "), ("]", " "), ("|", " "),
            ("/", " "), ("#", " "), ("→", " "), ("←", " "),
            ("♥", ""), ("☆", ""), ("♡", ""), ("©", ""), ("\\", ""),
            ("@", " at "), ("e.g.,", "for example, "), ("i.e.,", "that is, "),
            (" ,", ","), (" .", "."), (" !", "!"), (" ?", "?"), (" ;", ";"), (" :", ":"), (" '", "'"),
        ]
        for (k, v) in replacements { text = text.replacingOccurrences(of: k, with: v) }
        for dup in ["\"\"", "''", "``"] {
            while text.contains(dup) { text = text.replacingOccurrences(of: dup, with: String(dup.prefix(1))) }
        }
        text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if let last = text.last, !".!?;:,'\")]}…。」』】〉》›»".contains(last) { text += "." } else if text.isEmpty { text = "." }
        return "<\(lang)>\(text)</\(lang)>"
    }

    /// Paragraphs, then sentences packed up to maxLen characters.
    static func chunks(_ text: String, maxLen: Int) -> [String] {
        var out: [String] = []
        let paragraphs = text.components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        for p in paragraphs {
            var current = ""
            var sentences: [String] = []
            p.enumerateSubstrings(in: p.startIndex..., options: .bySentences) { s, _, _, _ in
                if let s = s?.trimmingCharacters(in: .whitespaces), !s.isEmpty { sentences.append(s) }
            }
            // a sentence over the limit is broken into pieces that fit: the model's memory grows steeply with
            // the input's length (one 250-character sentence took ~1.5 GB and got the app killed)
            for s in sentences.flatMap({ $0.count <= maxLen ? [$0] : Self.pieces(of: $0, maxLen: maxLen) }) {
                if current.count + s.count + 1 <= maxLen { current += (current.isEmpty ? "" : " ") + s }
                else { if !current.isEmpty { out.append(current) }; current = s }
            }
            if !current.isEmpty { out.append(current) }
        }
        return out
    }

    /// A long sentence in pieces of at most maxLen: whole clauses where a speaker would pause (after , ; : or a
    /// dash), packed together; a clause still too long is cut between words.
    private static func pieces(of sentence: String, maxLen: Int) -> [String] {
        var clauses: [String] = []
        var clause = ""
        for word in sentence.split(separator: " ") {
            clause += (clause.isEmpty ? "" : " ") + word
            if let last = word.last, ",;:".contains(last) || word == "—" || word == "–" {
                clauses.append(clause); clause = ""
            }
        }
        if !clause.isEmpty { clauses.append(clause) }
        let fitting = clauses.flatMap { $0.count <= maxLen ? [$0] : pack($0.split(separator: " ").map(String.init), maxLen) }
        return pack(fitting, maxLen)
    }

    /// Joins parts with spaces into as few strings of at most maxLen as possible, in order.
    private static func pack(_ parts: [String], _ maxLen: Int) -> [String] {
        var out: [String] = [], current = ""
        for p in parts {
            if current.isEmpty { current = p }
            else if current.count + 1 + p.count <= maxLen { current += " " + p }
            else { out.append(current); current = p }
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    static func debugLog(_ s: String) {
        #if DEBUG
        FileHandle.standardError.write(Data("HovirTTS \(s)\n".utf8))
        #endif
    }

    private static func floats(_ a: [Float], _ shape: [Int]) -> HVTensor {
        HVTensor.floats(a.withUnsafeBufferPointer { Data(buffer: $0) }, shape: shape.map { $0 as NSNumber })
    }

    private static func array(_ t: HVTensor) -> [Float] {
        t.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }
}
