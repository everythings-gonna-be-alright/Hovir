// The app's Leveller (Shared/Leveller.swift, compiled in as is) on 16 kHz float WAVs, in 100 ms chunks as the mic
// delivers them. Built and run by level.sh:
//   swiftc -O -parse-as-library Shared/Leveller.swift Tools/asr-bench/level.swift -o level
//   level in.wav out.wav [in.wav out.wav …]
import Foundation

@main struct Level {
    static func main() throws {
        let a = Array(CommandLine.arguments.dropFirst())
        guard a.count >= 2, a.count % 2 == 0 else { print("usage: level in.wav out.wav […]"); exit(2) }
        for i in stride(from: 0, to: a.count, by: 2) {
            let (rate, x) = try read(a[i])
            var l = Leveller(), y: [Float] = []
            for j in stride(from: 0, to: x.count, by: 1600) { y += l.process(Array(x[j..<min(j + 1600, x.count)])) }
            try write(a[i + 1], rate: rate, y)
        }
    }

    static func read(_ path: String) throws -> (Int, [Float]) {
        let d = try Data(contentsOf: URL(fileURLWithPath: path))
        func u32(_ o: Int) -> Int { Int(d[o]) | Int(d[o + 1]) << 8 | Int(d[o + 2]) << 16 | Int(d[o + 3]) << 24 }
        var o = 12, rate = 0
        while o + 8 <= d.count {
            let id = String(decoding: d[o..<o + 4], as: UTF8.self), n = u32(o + 4)
            if id == "fmt " { rate = u32(o + 12) }
            if id == "data" {
                let body = d[(o + 8)..<min(o + 8 + n, d.count)]
                return (rate, body.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) })
            }
            o += 8 + n + (n & 1)
        }
        throw CocoaError(.fileReadCorruptFile)
    }

    static func write(_ path: String, rate: Int, _ x: [Float]) throws {
        var d = Data()
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + x.count * 4); d.append(contentsOf: Array("WAVEfmt ".utf8))
        u32(16); u16(3); u16(1); u32(rate); u32(rate * 4); u16(4); u16(32)
        d.append(contentsOf: Array("data".utf8)); u32(x.count * 4)
        x.withUnsafeBytes { d.append(contentsOf: $0) }
        try d.write(to: URL(fileURLWithPath: path))
    }
}
