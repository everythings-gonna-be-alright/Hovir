import Foundation
import Testing
@testable import Hovir

/// Not a test: Tools/asr-bench/quality.sh speaks its corpus with the app's own Ukrainian voice through this, so the
/// dictation benchmark hears what the phone says (numbers spelled out, stress, the model). Runs only when asked:
///   TEST_RUNNER_HOVIR_RENDER=requests.tsv TEST_RUNNER_HOVIR_RENDER_MODEL=…/HolosTTS/onnx scripts/test.sh HolosCorpusRender
/// requests.tsv: out.wav <TAB> voice (female/male) <TAB> speed <TAB> text. Writes 32-bit float mono WAVs at the
/// voice's rate. The stress dictionary is the simulator app's (Settings › Voice downloads it), or
/// HOVIR_RENDER_STRESS=stress.trie copied in.
struct HolosCorpusRender {
    static let env = ProcessInfo.processInfo.environment

    @Test(.enabled(if: env["HOVIR_RENDER"] != nil)) func render() throws {
        let model = URL(fileURLWithPath: try #require(Self.env["HOVIR_RENDER_MODEL"]))
        if !StressDictionary.isInstalled, let trie = Self.env["HOVIR_RENDER_STRESS"] {
            try FileManager.default.createDirectory(at: StressDictionary.url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: URL(fileURLWithPath: trie), to: StressDictionary.url)
        }
        #expect(StressDictionary.isInstalled, "no stress dictionary: set HOVIR_RENDER_STRESS")
        let engine = try HolosEngine(dir: model)
        let requests = try String(contentsOfFile: try #require(Self.env["HOVIR_RENDER"]), encoding: .utf8)
        for line in requests.split(separator: "\n") {
            let f = line.split(separator: "\t", maxSplits: 3).map(String.init)
            guard f.count == 4, let speed = Float(f[2]) else { continue }
            let samples = try engine.tts.synthesize(engine.phonemes(f[3]), voice: HolosVoice.vector(f[1]), speed: speed)
            try Self.wav(samples, rate: engine.tts.sampleRate).write(to: URL(fileURLWithPath: f[0]))
        }
    }

    static func wav(_ x: [Float], rate: Int) -> Data {
        var d = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let bytes = UInt32(x.count * 4)
        d.append(contentsOf: Array("RIFF".utf8)); put(36 + bytes); d.append(contentsOf: Array("WAVEfmt ".utf8))
        put(UInt32(16)); put(UInt16(3)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate * 4)); put(UInt16(4)); put(UInt16(32))
        d.append(contentsOf: Array("data".utf8)); put(bytes)
        x.withUnsafeBytes { d.append(contentsOf: $0) }
        return d
    }
}
