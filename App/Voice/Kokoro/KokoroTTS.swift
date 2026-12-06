import Foundation

/// Kokoro-82M (hexgrad, Apache-2.0) reading English: misaki's pronunciation (EnglishG2P: dictionaries, Apple's
/// part-of-speech tagger, a small fallback network) turns text into phonemes, and one ONNX run turns up to 510 of them
/// into 24 kHz audio in a voice (a 510 × 256 style table, its row picked by the length). onnx-community's fp32 export
/// (its fp16 one comes out as NaN, silence, for many sentences in Heart, Sarah and Michael), on ONNX Runtime's CPU
/// provider. Not thread-safe: use from one serial queue.
final class KokoroTTS {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    let sampleRate = 24000
    private let session: HVOnnxSession
    private let g2p: EnglishG2P
    private let vocab: [Character: Int]
    private let dir: URL
    /// voices read so far (522 KB each), by id
    private var styles: [String: [Float]] = [:]

    /// ORT's threads: two, as for the other voices (more only contend)
    static let threads: Int32 = 2
    static let model = "model.onnx"
    /// misaki's dictionaries and fallback network, in the app (Resources/Misaki)
    static var misakiDir: URL { Bundle.main.bundleURL.appendingPathComponent("Misaki", isDirectory: true) }

    init(dir: URL) throws {
        self.dir = dir
        session = try HVOnnxSession(path: dir.appendingPathComponent(Self.model).path, threads: Self.threads)
        g2p = try EnglishG2P(british: false, dir: Self.misakiDir)
        vocab = try Self.vocab(Data(contentsOf: dir.appendingPathComponent("tokenizer.json")))
    }

    /// The phonemes misaki gives for this text.
    func phonemes(_ text: String) -> String { g2p.phonemize(text: KokoroText.normalize(text)).0 }

    /// A piece of text (a sentence or a few) in a voice: its audio.
    func synthesize(_ text: String, voice: String) throws -> [Float] {
        let style = try self.style(voice)
        var audio: [Float] = []
        for piece in KokoroText.pieces(phonemes(text)) {
            let ids = KokoroText.ids(piece, vocab: vocab)
            guard !ids.isEmpty else { continue }
            // the style for this length (the reference pipeline's pack[len - 1])
            let at = min(ids.count, KokoroText.maxIDs) - 1
            let row = Array(style[(at * 256)..<((at + 1) * 256)])
            let input = [0] + ids.map(Int64.init) + [0]
            let out = try session.run([
                "input_ids": HVTensor.int64s(Data(bytes: input, count: input.count * 8), shape: [1, input.count as NSNumber]),
                "style": HVTensor.floats(row.withUnsafeBufferPointer { Data(buffer: $0) }, shape: [1, 256]),
                "speed": HVTensor.floats(Data(bytes: [Float(1)], count: 4), shape: [1]),
            ], outputs: ["waveform"])
            guard let wave = out["waveform"] else { throw Failure(message: "Kokoro gave no audio") }
            let samples = wave.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            // an overflow inside the model comes out as NaN: silence that would play as if it were speech
            if samples.contains(where: { $0.isNaN }) { throw Failure(message: "Kokoro gave no sound") }
            // the model pads each run with ~0.35 s of silence before and ~0.55 s after: almost a second at every
            // join. Trimmed to a natural pause between sentences
            audio += KokoroText.trimSilence(samples, rate: sampleRate)
        }
        return audio
    }

    private func style(_ voice: String) throws -> [Float] {
        if let s = styles[voice] { return s }
        let data = try Data(contentsOf: Self.voiceURL(dir, voice))
        guard data.count == KokoroText.maxIDs * 256 * 4 else { throw Failure(message: "voice \(voice): wrong size") }
        let s = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        styles[voice] = s
        return s
    }

    static func voiceURL(_ dir: URL, _ voice: String) -> URL { dir.appendingPathComponent("voices/\(voice).bin") }

    /// tokenizer.json's model.vocab: one phoneme character -> its id.
    static func vocab(_ data: Data) throws -> [Character: Int] {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let model = json["model"] as? [String: Any], let v = model["vocab"] as? [String: Int] else {
            throw Failure(message: "tokenizer.json is not what the app expects")
        }
        var out: [Character: Int] = [:]
        for (k, id) in v where k.count == 1 { out[k.first!] = id }
        return out
    }
}

/// Phonemes into what Kokoro takes (pure: KokoroTests).
enum KokoroText {
    /// the most ids one run takes (the model's 512 positions less the two pads)
    static let maxIDs = 510

    /// Text in the pieces it is voiced in: whole sentences, a few together up to `maxLen` characters (a run of the
    /// model takes up to 510 phonemes, about 350 characters), but the first sentence alone, so speech starts after
    /// one sentence's synthesis while the rest is made.
    static func textPieces(_ text: String, maxLen: Int = 300) -> [String] {
        var pieces = Supertonic.chunks(text, maxLen: maxLen)
        guard !pieces.isEmpty else { return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : [text] }
        var sentences: [String] = []
        let first = pieces[0]
        first.enumerateSubstrings(in: first.startIndex..., options: .bySentences) { s, _, _, _ in
            if let s = s?.trimmingCharacters(in: .whitespaces), !s.isEmpty { sentences.append(s) }
        }
        if sentences.count > 1 {
            pieces[0] = sentences[0]
            pieces.insert(sentences.dropFirst().joined(separator: " "), at: 1)
        }
        return pieces
    }

    /// Silence before the first sound and after the last cut down to `lead` and `tail` seconds (sound: above
    /// `threshold`); quiet audio comes back as it is.
    static func trimSilence(_ audio: [Float], rate: Int, threshold: Float = 0.01, lead: Double = 0.1, tail: Double = 0.25) -> [Float] {
        guard let first = audio.firstIndex(where: { abs($0) > threshold }),
              let last = audio.lastIndex(where: { abs($0) > threshold }) else { return audio }
        let start = max(0, first - Int(lead * Double(rate)))
        let end = min(audio.count, last + 1 + Int(tail * Double(rate)))
        return Array(audio[start..<end])
    }

    private static let time = try! NSRegularExpression(pattern: #"\b([01]?\d|2[0-3]):([0-5]\d)\b"#)

    /// What misaki doesn't read well, said in words first: times ("7:30" as "7 30", "7:05" as "7 oh 5", "7:00" as "7").
    static func normalize(_ text: String) -> String {
        let ns = text as NSString
        var out = text
        for m in time.matches(in: text, range: NSRange(location: 0, length: ns.length)).reversed() {
            let hour = ns.substring(with: m.range(at: 1)), minutes = ns.substring(with: m.range(at: 2))
            let said = minutes == "00" ? hour : minutes.hasPrefix("0") ? "\(hour) oh \(minutes.dropFirst())" : "\(hour) \(minutes)"
            out = (out as NSString).replacingCharacters(in: m.range, with: said)
        }
        return out
    }

    /// Phoneme characters to ids; characters the model doesn't know (misaki's ❓ for a word it couldn't read) dropped.
    static func ids(_ phonemes: String, vocab: [Character: Int]) -> [Int] {
        phonemes.compactMap { vocab[$0] }
    }

    /// Phonemes cut into runs of at most `limit` characters, as the reference pipeline cuts them: at a sentence's end
    /// if one falls inside the limit, else at a colon or semicolon, a comma or dash, then a space.
    static func pieces(_ phonemes: String, limit: Int = maxIDs) -> [String] {
        var rest = Substring(phonemes.trimmingCharacters(in: .whitespaces))
        var out: [String] = []
        while rest.count > limit {
            let window = rest.prefix(limit)
            var cut: String.Index?
            for marks in [".!?…", ":;", ",—", " "] {
                if let i = window.lastIndex(where: { marks.contains($0) }), i > window.startIndex {
                    cut = window.index(after: i); break
                }
            }
            let end = cut ?? window.endIndex
            let piece = rest[..<end].trimmingCharacters(in: .whitespaces)
            if !piece.isEmpty { out.append(piece) }
            rest = rest[end...].drop(while: { $0 == " " })
        }
        let last = rest.trimmingCharacters(in: .whitespaces)
        if !last.isEmpty { out.append(last) }
        return out
    }
}
