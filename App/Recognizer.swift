import Foundation

/// tinyasr models + one live session. Not thread-safe: use from one serial queue.
final class Recognizer {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    enum Event {
        case commit([String])   // final words, appended
        case partial([String])  // replaces the previous partial
        case language(String)
        case endOfTurn(Double)
    }

    private let models: OpaquePointer
    private var session: OpaquePointer?
    let languages: [String]

    init() throws {
        guard let asrURL = Bundle.main.url(forResource: "en-ru-uk", withExtension: "tzf"),
              let vadURL = Bundle.main.url(forResource: "silero_vad", withExtension: "onnx") else {
            throw Failure(message: "model files are missing from the app bundle")
        }
        // tinyasr copies the bytes, so mapping keeps the peak at one copy
        let asr = try Data(contentsOf: asrURL, options: .alwaysMapped)
        let vad = try Data(contentsOf: vadURL, options: .alwaysMapped)
        var err = [CChar](repeating: 0, count: 512)
        let loaded: OpaquePointer? = asr.withUnsafeBytes { a in
            vad.withUnsafeBytes { v in
                tinyasr_load(a.bindMemory(to: UInt8.self).baseAddress, a.count,
                             v.bindMemory(to: UInt8.self).baseAddress, v.count, &err, err.count)
            }
        }
        guard let m = loaded else { throw Failure(message: "tinyasr: " + String(cString: err)) }
        models = m
        // the header's advice for Apple: performance cores only, on a user-initiated queue
        tinyasr_set_threads(m, Self.performanceCores())
        languages = (0..<tinyasr_lang_count(m)).compactMap { i in tinyasr_lang(m, i).map { String(cString: $0) } }
    }

    deinit {
        end()
        tinyasr_free(models)
    }

    /// langs: "" = every language of the model (each full pass runs once per language), "uk" = fixed.
    func begin(langs: String) {
        end()
        session = tinyasr_session_new(models, langs, nil, nil, 0)
    }

    func push(_ pcm: [Float]) -> [Event] {
        guard let s = session else { return [] }
        return Self.parse(pcm.withUnsafeBufferPointer { tinyasr_session_push(s, $0.baseAddress, $0.count) })
    }

    func finish() -> [Event] {
        guard let s = session else { return [] }
        let events = Self.parse(tinyasr_session_finish(s))
        end()
        return events
    }

    func end() {
        if let s = session { tinyasr_session_free(s) }
        session = nil
    }

    var currentLanguage: String? {
        guard let s = session, let p = tinyasr_session_lang(s) else { return nil }
        return String(cString: p)
    }

    private static func parse(_ json: UnsafePointer<CChar>?) -> [Event] {
        guard let json,
              let data = String(cString: json).data(using: .utf8),
              let items = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return [] }
        func words(_ any: Any?) -> [String] {
            // trimmed: words are joined with exactly one space downstream
            (any as? [[String: Any]])?.compactMap { ($0["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty } ?? []
        }
        return items.compactMap { e in
            switch e["type"] as? String {
            case "commit": return .commit(words(e["words"]))
            case "partial": return .partial(words(e["open"]) + words(e["tail"]))
            case "language": return (e["lang"] as? String).map { .language($0) }
            case "eou": return .endOfTurn((e["p"] as? Double) ?? 0)
            default: return nil
            }
        }
    }

    private static func performanceCores() -> UInt32 {
        var n: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.perflevel0.physicalcpu", &n, &size, nil, 0) == 0, n > 0 { return UInt32(n) }
        return 2
    }
}
