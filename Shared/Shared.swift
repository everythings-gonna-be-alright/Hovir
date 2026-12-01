import Foundation

// State shared between the app (which records + transcribes) and the keyboard (which inserts text).
// Data travels as a JSON file in the App Group container; Darwin notifications only say "look again"
// (they carry no payload). A file beats App Group UserDefaults here: cross-process defaults reads can be stale.
enum Bridge {
    static let appGroup = "group.com.mju5bgnrys.hovir"
    static let urlScheme = "hovir"

    enum Note: String {
        case start = "com.mju5bgnrys.hovir.start"    // keyboard -> app: begin an utterance
        case stop = "com.mju5bgnrys.hovir.stop"      // keyboard -> app: finish it
        case update = "com.mju5bgnrys.hovir.update"  // app -> keyboard: state.json changed
        case end = "com.mju5bgnrys.hovir.end"        // widget -> app: end the session (Live Activity Stop)
    }

    static func post(_ note: Note) {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(note.rawValue as CFString), nil, nil, true)
    }

    private static var stateURL: URL {
        let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
            ?? FileManager.default.temporaryDirectory
        return dir.appendingPathComponent("state.json")
    }

    static func load() -> SharedState {
        guard let data = try? Data(contentsOf: stateURL),
              let s = try? JSONDecoder().decode(SharedState.self, from: data) else { return SharedState() }
        return s
    }

    static func save(_ s: SharedState) {
        guard let data = try? JSONEncoder().encode(s) else { return }
        try? data.write(to: stateURL, options: .atomic)
    }

    // The keyboard can only write here with Full Access, so the file existing means "set up".
    private static var keyboardURL: URL { stateURL.deletingLastPathComponent().appendingPathComponent("keyboard.json") }

    static func markKeyboardReady() {
        try? JSONEncoder().encode(["seen": Date().timeIntervalSince1970]).write(to: keyboardURL, options: .atomic)
    }

    static var keyboardReady: Bool { FileManager.default.fileExists(atPath: keyboardURL.path) }

    // Recognition language, shared so the app's Settings and the keyboard's picker are one setting.
    // "" = automatic (Ukrainian + English). A file, like state.json, because cross-process defaults lag.
    private static var langsURL: URL { stateURL.deletingLastPathComponent().appendingPathComponent("langs.txt") }

    static var langs: String {
        get {
            // never chosen: the iPhone's language when Hovir has it, else English (not Auto)
            guard let v = try? String(contentsOf: langsURL, encoding: .utf8) else { return defaultLang }
            return languages.contains { $0.code == v } ? v : defaultLang  // a removed choice (ru) too
        }
        set { try? newValue.write(to: langsURL, atomically: true, encoding: .utf8) }
    }

    /// The first language preferred on this iPhone that Hovir recognizes (Ukrainian or English), else English.
    static var defaultLang: String {
        for id in Locale.preferredLanguages {
            let code = Locale(identifier: id).language.languageCode?.identifier ?? ""
            if code == "uk" || code == "en" { return code }
        }
        return "en"
    }

    /// Offered choices: code, short label (keyboard), full name (app). The model also knows Russian;
    /// it is deliberately not offered.
    static let languages: [(code: String, short: String, name: String)] = [
        ("", "Auto", "Automatic"), ("uk", "UA", "Українська"), ("en", "EN", "English"),
    ]
    /// What "Auto" decodes with: never the model's full list, which includes Russian.
    static let autoLangs = "uk,en"

    /// The tinyasr language list for a stored choice.
    /// While two-way translation is on (app only), both languages of the pair are recognized, whatever the choice.
    static func recognizerLangs(_ choice: String, translating: Bool = true) -> String {
        let pair = translatePair
        if translating && !pair.isEmpty { return pairLangs(pair).joined(separator: ",") }
        return choice.isEmpty ? autoLangs : choice
    }
}

struct SharedState: Codable {
    /// off | idle | listening | finishing
    var state = "off"
    /// seconds since 1970, refreshed every 2 s while the app holds a session; stale = app was killed
    var heartbeat: Double = 0
    /// bumps once per recording, so the keyboard knows when `committed` starts over
    var utterance = 0
    /// final text of the current utterance; append-only, the keyboard inserts the new suffix
    var committed = ""
    /// words not final yet (shown in the keyboard, never inserted)
    var partial = ""
    var lang = ""
    var error: String?
    /// mic level 0...1 while listening, for the keyboard's meter
    var level: Float = 0

    var alive: Bool { state != "off" && Date().timeIntervalSince1970 - heartbeat < 6 }
}

/// Darwin notification observer with closures. Callbacks arrive on the main thread.
final class DarwinObserver {
    private var handlers: [String: () -> Void] = [:]

    func observe(_ note: Bridge.Note, _ handler: @escaping () -> Void) {
        handlers[note.rawValue] = handler
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, name, _, _ in
                guard let observer, let name else { return }
                let me = Unmanaged<DarwinObserver>.fromOpaque(observer).takeUnretainedValue()
                let key = name.rawValue as String
                DispatchQueue.main.async { me.handlers[key]?() }
            },
            note.rawValue as CFString, nil, .deliverImmediately)
    }

    deinit {
        CFNotificationCenterRemoveEveryObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque())
    }
}

// MARK: - keyboard -> app hand-offs

/// A phrase the keyboard dictated by itself (in-keyboard engine): queued in the App Group because history
/// lives in the app's own Documents; the app moves these into History when it next runs.
struct QueuedDictation: Codable {
    var text: String
    var translation: String?
    var lang: String
    var date: Date
    var duration: Double
}

extension Bridge {
    private static var dir: URL { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)! }
    private static var queueURL: URL { dir.appendingPathComponent("history-queue.json") }
    private static var translateURL: URL { dir.appendingPathComponent("translate.txt") }

    static func queueHistory(_ item: QueuedDictation) {
        var all = (try? JSONDecoder().decode([QueuedDictation].self, from: Data(contentsOf: queueURL))) ?? []
        all.append(item)
        try? JSONEncoder().encode(all).write(to: queueURL, options: .atomic)
    }

    /// Reads and clears the queue.
    static func takeQueuedHistory() -> [QueuedDictation] {
        guard let data = try? Data(contentsOf: queueURL) else { return [] }
        try? FileManager.default.removeItem(at: queueURL)
        return (try? JSONDecoder().decode([QueuedDictation].self, from: data)) ?? []
    }

    /// Two-way live translation, shared by the app and the keyboard: "" = off, else a pair id ("uk-en").
    /// Each phrase is translated from the language it was spoken in to the other side of the pair.
    static var translatePair: String {
        get {
            let v = (try? String(contentsOf: translateURL, encoding: .utf8)) ?? ""
            return translatePairs.contains { $0.id == v } ? v : ""
        }
        set { try? newValue.write(to: translateURL, atomically: true, encoding: .utf8) }
    }

    /// Offered pairs. A new pair needs a recognition model for both of its languages; today's model
    /// covers Ukrainian and English.
    static let translatePairs: [(id: String, label: String, name: String)] = [
        ("uk-en", "UA ⇄ EN", "Українська ⇄ English"),
    ]

    static func pairLangs(_ pair: String) -> [String] { pair.split(separator: "-").map(String.init) }

    /// From/to for one phrase. Ukrainian vs English is decided by the script (exact for this pair),
    /// other pairs by the recognizer's detected language.
    static func direction(text: String, detected: String, pair: String) -> (from: String, to: String)? {
        let langs = pairLangs(pair)
        guard langs.count == 2 else { return nil }
        let cyrillic = text.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) }
        let from: String
        if Set(langs) == ["uk", "en"] { from = cyrillic ? "uk" : "en" }
        else { from = langs.contains(detected) ? detected : langs[0] }
        return (from, from == langs[0] ? langs[1] : langs[0])
    }

    /// "uk" -> "UA", else the code in capitals.
    static func shortName(_ code: String) -> String { code == "uk" ? "UA" : code.uppercased() }
}

// MARK: - keyboard layout

/// What the keyboard shows: one big tap-to-speak button, or a full typing keyboard with a mic key.
enum KeyboardLayout: String, CaseIterable {
    case voice, full
    var name: String { (self == .voice ? "Voice Only" : "Full Keyboard").localized }
}

extension Bridge {
    private static var layoutURL: URL { dir.appendingPathComponent("keyboard-layout.txt") }

    /// Chosen in the app's Settings, read by the keyboard each time it appears.
    static var keyboardLayout: KeyboardLayout {
        get { KeyboardLayout(rawValue: (try? String(contentsOf: layoutURL, encoding: .utf8)) ?? "") ?? .full }  // the full keyboard unless chosen otherwise
        set { try? newValue.rawValue.write(to: layoutURL, atomically: true, encoding: .utf8) }
    }
}

extension Bridge {
    private static var autocorrectOffURL: URL { dir.appendingPathComponent("autocorrect-off") }

    /// The full keyboard's autocorrect (on unless turned off in the app's Settings).
    static var keyboardAutocorrect: Bool {
        get { !FileManager.default.fileExists(atPath: autocorrectOffURL.path) }
        set {
            if newValue { try? FileManager.default.removeItem(at: autocorrectOffURL) }
            else { FileManager.default.createFile(atPath: autocorrectOffURL.path, contents: Data()) }
        }
    }
}

extension Bridge {
    private static var micSoundOffURL: URL { dir.appendingPathComponent("mic-sound-off") }
    private static var hapticsOnURL: URL { dir.appendingPathComponent("haptics-on") }

    private static var typedURL: URL { dir.appendingPathComponent("keyboard-typed.txt") }

    /// The app's utterance the Hovir keyboard last typed into a text field (written as it inserts the app's
    /// dictation). The Action Button dictation copies its text only when the keyboard didn't type it.
    static var keyboardTypedUtterance: Int {
        get { Int((try? String(contentsOf: typedURL, encoding: .utf8)) ?? "") ?? -1 }
        set { try? String(newValue).write(to: typedURL, atomically: true, encoding: .utf8) }
    }

    private static var keyboardHistoryOffURL: URL { dir.appendingPathComponent("keyboard-history-off") }

    /// Whether what's dictated through the keyboard goes into History (Settings › Input History; on by
    /// default). Off: the keyboard doesn't even queue it, and the app doesn't file it.
    static var keyboardHistory: Bool {
        get { !FileManager.default.fileExists(atPath: keyboardHistoryOffURL.path) }
        set {
            if newValue { try? FileManager.default.removeItem(at: keyboardHistoryOffURL) }
            else { FileManager.default.createFile(atPath: keyboardHistoryOffURL.path, contents: Data()) }
        }
    }

    private static var micGreyURL: URL { dir.appendingPathComponent("mic-grey") }

    /// The full keyboard's mic key in grey (like the other keys) instead of blue (Settings › Mic Key Color).
    static var keyboardMicGrey: Bool {
        get { FileManager.default.fileExists(atPath: micGreyURL.path) }
        set {
            if newValue { FileManager.default.createFile(atPath: micGreyURL.path, contents: Data()) }
            else { try? FileManager.default.removeItem(at: micGreyURL) }
        }
    }

    /// A light tap felt on every key press of the full keyboard (off unless turned on in the app's Settings,
    /// like the system keyboard's haptics).
    static var keyboardHaptics: Bool {
        get { FileManager.default.fileExists(atPath: hapticsOnURL.path) }
        set {
            if newValue { FileManager.default.createFile(atPath: hapticsOnURL.path, contents: Data()) }
            else { try? FileManager.default.removeItem(at: hapticsOnURL) }
        }
    }

    private static var keyboardDictationLangURL: URL { dir.appendingPathComponent("keyboard-dictation-lang.txt") }

    /// The language the keyboard's mic dictates in: the full layout's UA/EN key ("uk" / "en"), written at each
    /// mic tap; "" (voice layout) = the language chosen in the app. The app reads it for keyboard utterances.
    static var keyboardDictationLang: String {
        get { ((try? String(contentsOf: keyboardDictationLangURL, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        set { try? newValue.write(to: keyboardDictationLangURL, atomically: true, encoding: .utf8) }
    }

    /// The keyboard's begin/end dictation tones on the mic key (on unless turned off in the app's Settings).
    static var keyboardMicSound: Bool {
        get { !FileManager.default.fileExists(atPath: micSoundOffURL.path) }
        set {
            if newValue { try? FileManager.default.removeItem(at: micSoundOffURL) }
            else { FileManager.default.createFile(atPath: micSoundOffURL.path, contents: Data()) }
        }
    }
}

extension String {
    /// This English interface string in the user's language (the target's Localizable string catalog), for text
    /// built in code; SwiftUI literals (Text("…"), Button("…")) are looked up by themselves.
    var localized: String { NSLocalizedString(self, comment: "") }
}
