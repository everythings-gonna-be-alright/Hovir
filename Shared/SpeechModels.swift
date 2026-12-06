import Foundation

/// tinyasr's speech models: each recognizes a group of languages. en-ru-uk ships inside the app; the others are
/// downloaded on request (pinned by tinyasr commit and SHA-256, see scripts/build-tinyasr.sh) into the App Group
/// container, where the keyboard reads them too. One model is loaded at a time, so a language pair is offered only
/// when one model has both of its languages.
enum SpeechModel: String, CaseIterable, Sendable {
    case enRuUk = "en-ru-uk"
    case enEsItPt = "en-es-it-pt"
    case frDe = "fr-de"

    /// the tinyasr commit the downloads come from (the same as the bundled library's)
    static let commit = "5144cc9dc6251fc6f451d59f3431e1664ab07fc3"

    /// the languages Hovir offers from it (en-ru-uk also knows Russian; it's deliberately not offered)
    var languages: [String] {
        switch self {
        case .enRuUk: ["uk", "en"]
        case .enEsItPt: ["en", "es", "it", "pt"]
        case .frDe: ["fr", "de"]
        }
    }

    /// inside the app (nothing to download)
    var bundled: Bool { self == .enRuUk }

    /// the compressed download's SHA-256 (models/<name>.tzf.gz at `commit`)
    var sha256: String {
        switch self {
        case .enRuUk: "5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53"
        case .enEsItPt: "7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20"
        case .frDe: "bad824503ae2250abab9004e36e863746e540209e01200a2294314e185a6b226"
        }
    }

    /// the download's size (compressed), for "Get · 32 MB"
    var downloadMB: Int {
        switch self {
        case .enRuUk: 33
        case .enEsItPt: 32
        case .frDe: 32
        }
    }

    var remote: URL {
        URL(string: "https://raw.githubusercontent.com/dkaraush/tinyasr/\(Self.commit)/models/\(rawValue).tzf.gz")!
    }

    var fileName: String { rawValue + ".tzf" }

    /// where downloaded models live: the App Group container, so the keyboard reads the same files
    static var directory: URL {
        (Bridge.groupURL
            ?? FileManager.default.temporaryDirectory).appendingPathComponent("SpeechModels", isDirectory: true)
    }

    /// The model file on this iPhone: in the app for en-ru-uk (found from the app or one of its extensions),
    /// else downloaded; nil when it isn't here yet.
    var localURL: URL? {
        if bundled { return Self.bundledURL }
        let url = Self.directory.appendingPathComponent(fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    var isInstalled: Bool { localURL != nil }

    /// en-ru-uk inside the app (found from the app or one of its extensions), looked up once: the app doesn't change
    /// while it runs, and views asked for it many times in a body (~10 ms at each tab switch)
    private static let bundledURL: URL? = {
        let own = Bundle.main.bundleURL
        let app = own.pathExtension == "appex" ? own.deletingLastPathComponent().deletingLastPathComponent() : own
        let url = app.appendingPathComponent(SpeechModel.enRuUk.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : Bundle.main.url(forResource: SpeechModel.enRuUk.rawValue, withExtension: "tzf")
    }()

    /// The model a language is dictated with: English alone with the one inside the app.
    static func model(for lang: String) -> SpeechModel {
        allCases.first { $0.languages.contains(lang) } ?? .enRuUk
    }

    /// The one model with all these languages (a translation pair), or nil when none has them all.
    static func model(forAll langs: [String]) -> SpeechModel? {
        allCases.first { m in langs.allSatisfy(m.languages.contains) }
    }
}
