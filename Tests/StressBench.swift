import Foundation
import Testing
@testable import Hovir

/// Not a test: Tools/tts-bench/stress_bench.py scores the Ukrainian voices' stress on stressed audiobook text through
/// this, the app's own stress step. Runs only when asked:
///   TEST_RUNNER_HOVIR_STRESS_IN=plain.txt TEST_RUNNER_HOVIR_STRESS_OUT=out.txt scripts/test.sh StressBench
/// One sentence per line in, the same line stressed out. The stress dictionary is the simulator app's, or
/// HOVIR_RENDER_STRESS=stress.trie copied in (as HolosCorpusRender); without either, tinyAccent alone.
struct StressBench {
    static let env = ProcessInfo.processInfo.environment

    @Test(.enabled(if: env["HOVIR_STRESS_IN"] != nil)) func stress() throws {
        if !StressDictionary.isInstalled, let trie = Self.env["HOVIR_RENDER_STRESS"] {
            try FileManager.default.createDirectory(at: StressDictionary.url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: URL(fileURLWithPath: trie), to: StressDictionary.url)
        }
        let stress = try UkrainianStress(dictionary: StressDictionary.isInstalled ? StressDictionary.url : nil)
        let lines = try String(contentsOfFile: try #require(Self.env["HOVIR_STRESS_IN"]), encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
        let out = lines.map { stress.apply(String($0)) }.joined(separator: "\n")
        try out.write(toFile: try #require(Self.env["HOVIR_STRESS_OUT"]), atomically: true, encoding: .utf8)
    }
}
