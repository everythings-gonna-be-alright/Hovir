import Accelerate
import Foundation

/// misaki's fallback for words no dictionary has: a small BART (PeterReid/graphemes_to_phonemes_en_us, Apache-2.0:
/// d_model 128, one encoder and one decoder layer) spelling a word's letters as phonemes, greedy. Plain Swift on the
/// CPU (MisakiSwift ran it on MLX, which would put it on the GPU: refused in the background). Matches the reference
/// model word for word (KokoroTests). Reads us_bart.safetensors + us_bart_config.json from Resources/Misaki.
final class MisakiFallback {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private struct Linear {
        let w: [Float], b: [Float], inputs: Int, outputs: Int
        func callAsFunction(_ x: [Float]) -> [Float] {
            vDSP.add(MisakiFallback.multiply(w, x, rows: outputs, columns: inputs), b)
        }
    }

    private struct Norm {
        let w: [Float], b: [Float]
        func callAsFunction(_ x: [Float]) -> [Float] {
            let n = Float(x.count)
            let mean = x.reduce(0, +) / n
            let variance = x.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / n
            let inv = 1 / (variance + 1e-5).squareRoot()
            return (0..<x.count).map { (x[$0] - mean) * inv * w[$0] + b[$0] }
        }
    }

    private struct Attention {
        let q, k, v, out: Linear
        let heads: Int
        /// one query against the keys and values given (each a row of d_model)
        func attend(_ query: [Float], keys: [[Float]], values: [[Float]]) -> [Float] {
            let d = query.count, hd = d / heads, scale = 1 / Float(hd).squareRoot()
            var result = [Float](repeating: 0, count: d)
            for h in 0..<heads {
                let r = (h * hd)..<((h + 1) * hd)
                var scores = keys.map { key in zip(query[r], key[r]).reduce(0) { $0 + $1.0 * $1.1 } * scale }
                let top = scores.max() ?? 0
                scores = scores.map { exp($0 - top) }
                let total = scores.reduce(0, +)
                for (j, s) in scores.enumerated() {
                    let p = s / total
                    for i in r { result[i] += p * values[j][i] }
                }
            }
            return out(result)
        }
    }

    private struct Layer {
        let selfAttention: Attention, selfNorm: Norm
        let cross: Attention?, crossNorm: Norm?
        let fc1, fc2: Linear, finalNorm: Norm
        func feedForward(_ x: [Float]) -> [Float] {
            // exact GELU (erf), as the model's "gelu"
            fc2(fc1(x).map { 0.5 * $0 * (1 + erf($0 / Float(2).squareRoot())) })
        }
    }

    private let embeddings: [Float], encoderPositions: [Float], decoderPositions: [Float], logitBias: [Float]
    private let encoderNorm, decoderNorm: Norm
    private let encoder, decoder: [Layer]
    private let d: Int, vocab: Int, positions: Int
    private let bos: Int, eos: Int, decoderStart: Int
    private let graphemes: [Character: Int]
    private let phonemes: [Character]
    /// the longest spelling it may give (tokens)
    static let maxLength = 50

    init(dir: URL) throws {
        let config = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("us_bart_config.json"))) as? [String: Any] ?? [:]
        guard let d = config["d_model"] as? Int, let vocab = config["vocab_size"] as? Int,
              let gchars = config["grapheme_chars"] as? String, let pchars = config["phoneme_chars"] as? String else {
            throw Failure(message: "fallback config.json is not what the app expects")
        }
        self.d = d; self.vocab = vocab
        positions = config["max_position_embeddings"] as? Int ?? 64
        bos = config["bos_token_id"] as? Int ?? 1
        eos = config["eos_token_id"] as? Int ?? 2
        decoderStart = config["decoder_start_token_id"] as? Int ?? bos
        var g: [Character: Int] = [:]
        for (i, c) in gchars.enumerated() where g[c] == nil { g[c] = i }
        graphemes = g
        phonemes = Array(pchars)

        let t = try Self.safetensors(dir.appendingPathComponent("us_bart.safetensors"))
        func tensor(_ name: String) throws -> [Float] {
            guard let v = t[name] else { throw Failure(message: "fallback model: no \(name)") }
            return v
        }
        func linear(_ name: String) throws -> Linear {
            let w = try tensor(name + ".weight"), b = try tensor(name + ".bias")
            return Linear(w: w, b: b, inputs: w.count / b.count, outputs: b.count)
        }
        func norm(_ name: String) throws -> Norm { Norm(w: try tensor(name + ".weight"), b: try tensor(name + ".bias")) }
        func attention(_ name: String, heads: Int) throws -> Attention {
            Attention(q: try linear(name + ".q_proj"), k: try linear(name + ".k_proj"), v: try linear(name + ".v_proj"),
                      out: try linear(name + ".out_proj"), heads: heads)
        }
        let encHeads = config["encoder_attention_heads"] as? Int ?? 1, decHeads = config["decoder_attention_heads"] as? Int ?? 1
        embeddings = try tensor("model.shared.weight")
        encoderPositions = try tensor("model.encoder.embed_positions.weight")
        decoderPositions = try tensor("model.decoder.embed_positions.weight")
        logitBias = t["final_logits_bias"] ?? [Float](repeating: 0, count: vocab)
        encoderNorm = try norm("model.encoder.layernorm_embedding")
        decoderNorm = try norm("model.decoder.layernorm_embedding")
        encoder = try (0..<(config["encoder_layers"] as? Int ?? 1)).map {
            let k = "model.encoder.layers.\($0)"
            return Layer(selfAttention: try attention(k + ".self_attn", heads: encHeads), selfNorm: try norm(k + ".self_attn_layer_norm"),
                         cross: nil, crossNorm: nil, fc1: try linear(k + ".fc1"), fc2: try linear(k + ".fc2"),
                         finalNorm: try norm(k + ".final_layer_norm"))
        }
        decoder = try (0..<(config["decoder_layers"] as? Int ?? 1)).map {
            let k = "model.decoder.layers.\($0)"
            return Layer(selfAttention: try attention(k + ".self_attn", heads: decHeads), selfNorm: try norm(k + ".self_attn_layer_norm"),
                         cross: try attention(k + ".encoder_attn", heads: decHeads), crossNorm: try norm(k + ".encoder_attn_layer_norm"),
                         fc1: try linear(k + ".fc1"), fc2: try linear(k + ".fc2"), finalNorm: try norm(k + ".final_layer_norm"))
        }
        guard embeddings.count == vocab * d else { throw Failure(message: "fallback model: embeddings of the wrong size") }
    }

    /// misaki's interface: the word's phonemes and a rating (1: a guess).
    func callAsFunction(_ word: MToken) -> (String, Int) { (spell(word.text), 1) }

    /// A word's letters as phonemes.
    func spell(_ word: String) -> String {
        let ids = [bos] + word.map { graphemes[$0] ?? 3 } + [eos]
        guard ids.count + 2 <= positions else { return "" }
        let memory = encode(ids)
        return generate(memory).map { $0 > 3 && $0 < phonemes.count ? String(phonemes[$0]) : "" }.joined()
    }

    private func row(_ m: [Float], _ i: Int) -> [Float] { Array(m[(i * d)..<((i + 1) * d)]) }
    private func add(_ a: [Float], _ b: [Float]) -> [Float] { vDSP.add(a, b) }

    private func encode(_ ids: [Int]) -> [[Float]] {
        // learned positions start at 2 (BART's offset)
        var h = ids.enumerated().map { encoderNorm(add(row(embeddings, $0.element), row(encoderPositions, $0.offset + 2))) }
        for layer in encoder {
            let keys = h.map { layer.selfAttention.k($0) }, values = h.map { layer.selfAttention.v($0) }
            h = h.map { x in layer.selfNorm(add(x, layer.selfAttention.attend(layer.selfAttention.q(x), keys: keys, values: values))) }
            h = h.map { x in layer.finalNorm(add(x, layer.feedForward(x))) }
        }
        return h
    }

    /// Greedy decoding, one token a step, keys and values of earlier steps kept.
    private func generate(_ memory: [[Float]]) -> [Int] {
        let crossKV = decoder.map { l in (memory.map { l.cross!.k($0) }, memory.map { l.cross!.v($0) }) }
        var cacheK = [[[Float]]](repeating: [], count: decoder.count), cacheV = cacheK
        var token = decoderStart, out: [Int] = []
        let limit = min(Self.maxLength, positions - 2)
        for step in 0..<limit {
            var x = decoderNorm(add(row(embeddings, token), row(decoderPositions, step + 2)))
            for (n, l) in decoder.enumerated() {
                cacheK[n].append(l.selfAttention.k(x)); cacheV[n].append(l.selfAttention.v(x))
                x = l.selfNorm(add(x, l.selfAttention.attend(l.selfAttention.q(x), keys: cacheK[n], values: cacheV[n])))
                x = l.crossNorm!(add(x, l.cross!.attend(l.cross!.q(x), keys: crossKV[n].0, values: crossKV[n].1)))
                x = l.finalNorm(add(x, l.feedForward(x)))
            }
            // tied output layer: the embeddings
            let logits = vDSP.add(Self.multiply(embeddings, x, rows: vocab, columns: d), logitBias)
            let next = logits.indices.max { logits[$0] < logits[$1] } ?? eos
            if next == eos { break }
            out.append(next)
            token = next
        }
        return out
    }

    /// A row-major matrix times a vector.
    fileprivate static func multiply(_ m: [Float], _ x: [Float], rows: Int, columns: Int) -> [Float] {
        var y = [Float](repeating: 0, count: rows)
        vDSP_mmul(m, 1, x, 1, &y, 1, vDSP_Length(rows), 1, vDSP_Length(columns))
        return y
    }

    /// A safetensors file's float32 tensors, by name.
    static func safetensors(_ url: URL) throws -> [String: [Float]] {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count >= 8 else { throw Failure(message: "safetensors: too short") }
        let n = data.prefix(8).enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
        guard 8 + n <= data.count, let header = try JSONSerialization.jsonObject(with: data.subdata(in: 8..<(8 + n))) as? [String: Any] else {
            throw Failure(message: "safetensors: bad header")
        }
        var out: [String: [Float]] = [:]
        for (name, value) in header where name != "__metadata__" {
            guard let info = value as? [String: Any], info["dtype"] as? String == "F32",
                  let offsets = info["data_offsets"] as? [Int], offsets.count == 2 else { continue }
            let start = 8 + n + offsets[0], end = 8 + n + offsets[1]
            guard start <= end, end <= data.count else { throw Failure(message: "safetensors: \(name) out of bounds") }
            out[name] = data.subdata(in: start..<end).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }
        return out
    }
}
