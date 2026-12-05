import Foundation

/// HolosTTS (patriotyk, MIT; https://huggingface.co/patriotyk/HolosTTS): a Ukrainian voice, the FP32 ONNX
/// bundle on ONNX Runtime's CPU provider (no GPU: it keeps reading with the screen locked, and it's small).
/// A port of the reference Kotlin runner's whole-utterance path (holos_onnx/kotlin, HolosOnnx.kt):
/// phonemes -> tokens -> encoder (features, durations) -> prosody (F0, energy) -> decoder -> 24 kHz audio.
/// One step of Hovir's own between prosody and decoder: question-like rises before commas capped (CommaIntonation).
/// Not thread-safe: use from one serial queue.
final class HolosTTS {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    let sampleRate: Int
    private let samplesPerFrame: Int
    private let maxFrames: Int
    private let vocab: [String: Int64]
    private let encoder: HVOnnxSession
    private let prosody: HVOnnxSession
    private let decoder: HVOnnxSession

    /// The files of the bundle (onnx/ in the Hugging Face repository).
    static let files = ["holos_onnx.json", "encoder.onnx", "prosody.onnx", "decoder.onnx"]

    init(bundle: URL) throws {
        let manifestData = try Data(contentsOf: bundle.appendingPathComponent("holos_onnx.json"))
        guard let manifest = try JSONSerialization.jsonObject(with: manifestData) as? [String: Any],
              let names = manifest["vocab"] as? [String],
              let rate = manifest["sample_rate"] as? Int,
              let perFrame = manifest["samples_per_frame"] as? Int,
              let frames = manifest["max_frames"] as? Int else { throw Failure(message: "HolosTTS manifest unreadable") }
        sampleRate = rate
        samplesPerFrame = perFrame
        maxFrames = frames
        var v: [String: Int64] = [:]
        for (i, name) in names.enumerated() where v[name] == nil { v[name] = Int64(i) }
        vocab = v
        func load(_ key: String) throws -> HVOnnxSession {
            let file = (manifest[key] as? String) ?? "\(key).onnx"
            return try HVOnnxSession(path: bundle.appendingPathComponent(file).path, format: nil, cacheDir: nil)
        }
        encoder = try load("encoder")
        prosody = try load("prosody")
        decoder = try load("decoder")
    }

    /// One utterance (a sentence or so: at most 25 s) of phonemes, as float samples at `sampleRate`.
    /// voice: 256 numbers; speed > 1 speaks faster.
    func synthesize(_ phonemes: String, voice: [Float], speed: Float = 1) throws -> [Float] {
        guard voice.count == 256 else { throw Failure(message: "a HolosTTS voice has 256 values") }
        // characters the model doesn't know are dropped, as the Python and Kotlin tokenizers do
        var tokens: [Int64] = [0]
        var symbols = ["^"]   // what each token is (CommaIntonation finds the commas by it)
        for scalar in phonemes.unicodeScalars {
            if let t = vocab[String(scalar)] { tokens.append(t); symbols.append(String(scalar)) }
        }
        tokens.append(0)
        symbols.append("$")
        guard tokens.count > 2 else { return [] }
        let length = tokens.count

        let voiceTensor = HVTensor.floats(Self.data(voice), shape: [1, 256])
        let encoded = try run(encoder, [
            "tokens": HVTensor.int64s(Self.data(tokens), shape: [1, NSNumber(value: length)]),
            "voice": voiceTensor,
            "speed": HVTensor.floats(Self.data([speed]), shape: [1]),
        ], ["acoustic_tokens", "prosodic_tokens", "durations"])
        let durations: [Int64] = Self.values(encoded["durations"]!)
        guard durations.allSatisfy({ $0 >= 0 }) else { throw Failure(message: "negative durations") }
        let frames = Int(durations.reduce(0, +))
        guard frames >= 1, frames <= maxFrames else { throw Failure(message: "\(frames) frames: split the text into sentences") }
        var frameToToken = [Int64](); frameToToken.reserveCapacity(frames)
        for (token, d) in durations.enumerated() { frameToToken += Array(repeating: Int64(token), count: Int(d)) }
        let frameTensor = HVTensor.int64s(Self.data(frameToToken), shape: [NSNumber(value: frames)])

        let pitch = try run(prosody, [
            "prosodic_tokens": encoded["prosodic_tokens"]!,
            "frame_to_token": frameTensor,
            "voice": voiceTensor,
        ], ["f0", "energy"])
        // a comma that the voice would lift into a question: its pitch capped (CommaIntonation, Tools/tts-bench)
        let rawF0 = pitch["f0"]!
        let raw: [Float] = Self.values(rawF0)
        // two pitch values per frame: each value's token
        let perFrame = max(1, raw.count / max(1, frames))
        let valueToToken = frameToToken.flatMap { Array(repeating: Int($0), count: perFrame) }
        let f0 = CommaIntonation.capRises(f0: raw, valueToToken: valueToToken, symbols: symbols)
        let f0Tensor = HVTensor.floats(Self.data(f0), shape: rawF0.shape)

        let decoded = try run(decoder, [
            "acoustic_tokens": encoded["acoustic_tokens"]!,
            "frame_to_token": frameTensor,
            "f0": f0Tensor,
            "energy": pitch["energy"]!,
            "voice": voiceTensor,
        ], ["audio", "audio_lengths"])
        let audio: [Float] = Self.values(decoded["audio"]!)
        let count = min(Int((Self.values(decoded["audio_lengths"]!) as [Int64]).first ?? 0), audio.count)
        guard count == frames * samplesPerFrame else { throw Failure(message: "decoder returned \(count) samples") }
        let out = Array(audio.prefix(count))
        guard out.allSatisfy(\.isFinite) else { throw Failure(message: "non-finite audio") }
        return out
    }

    private func run(_ session: HVOnnxSession, _ inputs: [String: HVTensor], _ outputs: [String]) throws -> [String: HVTensor] {
        try session.run(inputs, outputs: outputs)
    }

    private static func data<T>(_ values: [T]) -> Data { values.withUnsafeBufferPointer { Data(buffer: $0) } }

    private static func values<T>(_ t: HVTensor) -> [T] {
        t.data.withUnsafeBytes { Array($0.bindMemory(to: T.self)) }
    }
}
