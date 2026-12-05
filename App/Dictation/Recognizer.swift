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

    /// The end-of-turn confidence at which tinyasr ends a sentence at a pause: 0.8 with Hovir's patch
    /// (scripts/tinyasr-patches/eou-threshold.patch; upstream 0.5, which turned pauses at commas into "?" and ".").
    /// The phrase feed closes a phrase at the same value. Keep the two equal.
    static let sentenceEnd = 0.8

    private let models: OpaquePointer
    private var session: OpaquePointer?
    let languages: [String]
    /// Beam 4 for the final text (the session's default), with a greedy fallback: in heavy noise beam 4 sometimes
    /// returns nothing for a whole phrase that greedy still hears (Tools/asr-bench: beam 4 + fallback is the best
    /// clean and in noise). The utterance's audio is kept until a word comes out; if none does, it's decoded again.
    private var langs = ""
    private var heard = false
    private var kept: [Float] = []
    private static let keepMax = 16_000 * 120   // two minutes

    /// the speech model loaded: en-ru-uk (inside the app) unless another language group was downloaded and chosen
    let model: SpeechModel

    init(model: SpeechModel = .enRuUk) throws {
        guard let asrURL = model.localURL else {
            throw Failure(message: String(format: "Download %@ in Settings › Dictation first.".localized,
                                          model.languages.map(Bridge.languageName).joined(separator: ", ")))
        }
        guard let vadURL = Bundle.main.url(forResource: "silero_vad", withExtension: "onnx") else {
            throw Failure(message: "model files are missing from the app bundle")
        }
        self.model = model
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
        session = tinyasr_session_new(models, langs, nil, nil, 0, 0)   // 0: beam 4; 0: not low-CPU (as benchmarked)
        self.langs = langs
        heard = false
        kept = []
        committedUntil = 0
    }

    /// Where the last committed word ended, in seconds of this session's audio (0 before any).
    private(set) var committedUntil = 0.0

    func push(_ pcm: [Float]) -> [Event] {
        guard let s = session else { return [] }
        if !heard && kept.count < Self.keepMax { kept += pcm }
        return note(parse(pcm.withUnsafeBufferPointer { tinyasr_session_push(s, $0.baseAddress, $0.count) }))
    }

    func finish() -> [Event] {
        guard let s = session else { return [] }
        var events = note(parse(tinyasr_session_finish(s)))
        end()
        if !heard, !kept.isEmpty, let words = greedy(kept), !words.isEmpty { events.append(.commit(words)) }
        kept = []
        return events
    }

    /// Once a word has come out, the audio isn't needed for the fallback any more.
    private func note(_ events: [Event]) -> [Event] {
        if !heard, events.contains(where: { if case .commit(let w) = $0 { !w.isEmpty } else { false } }) {
            heard = true
            kept = []
        }
        return events
    }

    /// The whole utterance again, greedily (tinyasr's file pass, beam 1).
    private func greedy(_ pcm: [Float]) -> [String]? {
        let file = pcm.withUnsafeBufferPointer { tinyasr_file_new(models, $0.baseAddress, $0.count, langs, 1) }
        guard let file else { return nil }
        defer { tinyasr_file_free(file) }
        var words: [String] = []
        while let piece = tinyasr_file_next(file) {
            guard let data = String(cString: piece).data(using: .utf8),
                  let items = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { continue }
            words += items.compactMap { ($0["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        return words
    }

    func end() {
        if let s = session { tinyasr_session_free(s) }
        session = nil
    }

    var currentLanguage: String? {
        guard let s = session, let p = tinyasr_session_lang(s) else { return nil }
        return String(cString: p)
    }

    private func parse(_ json: UnsafePointer<CChar>?) -> [Event] {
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
            case "commit":
                if let end = ((e["words"] as? [[String: Any]])?.last?["end"] as? Double) { committedUntil = end }
                return .commit(words(e["words"]))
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
