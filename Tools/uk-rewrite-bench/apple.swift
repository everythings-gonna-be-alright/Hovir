// Apple's on-device model (Apple Intelligence) with the app's clean-up instructions, as Rewriter runs it.
// usage: apple CASES INSTRUCTIONS_FILE OUT.tsv
import Foundation
import FoundationModels

let args = CommandLine.arguments
let lines = try! String(contentsOfFile: args[1], encoding: .utf8).split(separator: "\n").dropFirst()
let instructions = try! String(contentsOfFile: args[2], encoding: .utf8)
var out = ""
for line in lines {
    let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
    guard f.count >= 4 else { continue }
    let start = Date()
    var text = ""
    do {
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        let session = LanguageModelSession(model: model, instructions: instructions)
        text = try await session.respond(to: "Dictated text (Ukrainian):\n\(f[2])").content
            .trimmingCharacters(in: .whitespacesAndNewlines)
    } catch { text = "" }
    let ms = Int(Date().timeIntervalSince(start) * 1000)
    out += "\(f[0])\t\(text.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " "))\t\(ms)\n"
}
try! out.write(toFile: args[3], atomically: true, encoding: .utf8)
print("apple: done")
