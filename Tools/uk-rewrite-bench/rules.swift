// Rule-based clean-up of Ukrainian dictation (no model): what a deterministic pass can do.
// usage: rules CASES OUT_DIR   -> OUT_DIR/rules.tsv (full clean-up) and OUT_DIR/../stages/clean.tsv (words only:
// fillers, repeats and spelling fixed, no punctuation or capitals; the punctuation model's input in "pcs+rules")
import AppKit
import Foundation

let args = CommandLine.arguments
let lines = try! String(contentsOfFile: args[1], encoding: .utf8).split(separator: "\n").dropFirst()
let outDir = URL(fileURLWithPath: args[2])
let stageDir = outDir.deletingLastPathComponent().appendingPathComponent("stages")
try? FileManager.default.createDirectory(at: stageDir, withIntermediateDirectories: true)

let speller = NSSpellChecker.shared

let fillers: Set<String> = ["е", "е-е", "е-е-е", "ее", "еее", "ем", "емм", "м", "мм", "ммм", "гм"]
let questionStarts: Set<String> = ["чи", "де", "чому", "хто", "скільки", "куди", "звідки", "навіщо", "можеш",
                                   "можете", "що"]
let commaBefore: Set<String> = ["що", "щоб", "бо", "але", "який", "яка", "яке", "які", "якого", "якої", "яку",
                                "яким", "якій", "куди", "тому"]
let commaAfterFirst: Set<String> = ["привіт", "вибач", "добре", "так", "ні", "слухай"]

func editDistance(_ a: String, _ b: String) -> Int {
    let a = Array(a), b = Array(b)
    if a.isEmpty { return b.count }
    var row = Array(0...b.count)
    for i in 1...a.count {
        var prev = row[0]; row[0] = i
        for j in stride(from: 1, through: b.count, by: 1) {
            let cur = row[j]
            row[j] = min(row[j] + 1, row[j-1] + 1, prev + (a[i-1] == b[j-1] ? 0 : 1))
            prev = cur
        }
    }
    return row[b.count]
}

/// A misspelled word becomes the dictionary's first close guess (this also puts back a missing apostrophe).
func spell(_ w: String) -> String {
    let range = NSRange(location: 0, length: (w as NSString).length)
    let bad = speller.checkSpelling(of: w, startingAt: 0, language: "uk", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil)
    guard bad.location != NSNotFound else { return w }
    let guesses = speller.guesses(forWordRange: range, in: w, language: "uk", inSpellDocumentWithTag: 0) ?? []
    // the first letter stays (a name like "ірою" isn't turned into "вірою"); short words (≤ 4 letters, often
    // names: "ірою" -> "ікрою") only get an apostrophe put back
    let apostropheOnly = { (g: String) in g.replacingOccurrences(of: "ʼ", with: "").replacingOccurrences(of: "’", with: "")
        .replacingOccurrences(of: "'", with: "").lowercased() == w }
    guard let g = guesses.first(where: {
        !$0.contains(" ") && editDistance($0.lowercased(), w) <= 2 && $0.lowercased().first == w.first
            && (w.count > 4 || apostropheOnly($0))
    }) else { return w }
    return g.replacingOccurrences(of: "ʼ", with: "’").replacingOccurrences(of: "'", with: "’")
}

func clean(_ raw: String) -> [String] {
    var ws = raw.split(separator: " ").map(String.init).filter { !fillers.contains($0) }
    if ws.first == "ну", ws.count > 1 { ws.removeFirst() }
    // a word or two said twice in a row
    var out: [String] = []
    for w in ws {
        if out.last == w { continue }
        out.append(w)
        if out.count >= 4, out[out.count - 4] == out[out.count - 2], out[out.count - 3] == out[out.count - 1] {
            out.removeLast(2)
        }
    }
    return out.map(spell)
}

func punctuate(_ ws: [String]) -> String {
    guard !ws.isEmpty else { return "" }
    var parts: [String] = []
    for (i, w) in ws.enumerated() {
        let lower = w.lowercased()
        var piece = w
        if i > 0, commaBefore.contains(lower), !(lower == "що" && ws[i-1].lowercased() == "тому"),
           !(parts.last?.hasSuffix(",") ?? false) {
            parts[parts.count - 1] += ","
        }
        // "будь ласка" set off by commas inside a sentence
        if lower == "будь", i + 1 < ws.count, ws[i+1].lowercased() == "ласка", i > 0, !(parts.last?.hasSuffix(",") ?? false) {
            parts[parts.count - 1] += ","
        }
        if lower == "ласка", i > 0, ws[i-1].lowercased() == "будь", i + 1 < ws.count { piece += "," }
        parts.append(piece)
        if i == 0, ws.count > 1, commaAfterFirst.contains(lower) { parts[0] += "," }
    }
    var s = parts.joined(separator: " ")
    let first = ws[0].lowercased()
    let question = questionStarts.contains(first) || ws.contains("чи") || (first == "а" && ws.count > 1 && questionStarts.union(["як"]).contains(ws[1]))
    s += question ? "?" : "."
    return s.prefix(1).uppercased() + s.dropFirst()
}

/// After the punctuation model: a capital in mid-sentence stays only if the word isn't a lowercase dictionary
/// word (names like "Тараса", "Львова" stay; "сказав Пити", "з Днем" don't).
func fixCase(_ text: String) -> String {
    var words = text.split(separator: " ").map(String.init)
    for i in words.indices.dropFirst() {
        let prev = words[i - 1]
        guard let first = words[i].first, first.isUppercase, !".?!".contains(prev.last ?? " ") else { continue }
        let core = words[i].trimmingCharacters(in: .punctuationCharacters)
        let lower = core.lowercased()
        let bad = speller.checkSpelling(of: lower, startingAt: 0, language: "uk", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil)
        if bad.location == NSNotFound, core.dropFirst().allSatisfy({ $0.isLowercase || !$0.isLetter }) {
            words[i] = words[i].replacingOccurrences(of: core, with: lower)
        }
    }
    return words.joined(separator: " ")
}

if args.count > 3, args[3] == "--case" {
    // usage: rules IN.tsv OUT.tsv --case
    var out = ""
    for line in try! String(contentsOfFile: args[1], encoding: .utf8).split(separator: "\n") {
        let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        out += "\(f[0])\t\(fixCase(f[1]).replacingOccurrences(of: "тому, що", with: "тому що"))\t\(f[2])\n"
    }
    try! out.write(toFile: args[2], atomically: true, encoding: .utf8)
    print("rules --case: done")
    exit(0)
}

var full = "", stage = ""
for line in lines {
    let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
    guard f.count >= 4 else { continue }
    let start = Date()
    let ws = clean(f[2])
    let out = punctuate(ws)
    let ms = Date().timeIntervalSince(start) * 1000
    full += "\(f[0])\t\(out)\t\(Int(ms))\n"
    stage += "\(f[0])\t\(ws.joined(separator: " "))\t\(Int(ms))\n"
}
try! full.write(to: outDir.appendingPathComponent("rules.tsv"), atomically: true, encoding: .utf8)
try! stage.write(to: stageDir.appendingPathComponent("clean.tsv"), atomically: true, encoding: .utf8)
print("rules: done")
