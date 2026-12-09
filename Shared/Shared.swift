import Foundation
import UIKit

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

    /// The App Group's folder, looked up once: the lookup is slow (milliseconds), and views asked for it many
    /// times in a body (which speech models are here, for each language and pair): ~10 ms at every tab switch.
    static let groupURL: URL? = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)

    private static var stateURL: URL {
        let dir = groupURL ?? FileManager.default.temporaryDirectory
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
        // which install of the app it ran in (the app's bundle path changes with every install and update):
        // after an update iOS can drop the keyboard's Full Access, and a keyboard without it can't write here,
        // so the app sees "not since this install" (keyboardNeedsCheck)
        let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().path
        let data = try? JSONSerialization.data(withJSONObject: ["seen": Date().timeIntervalSince1970, "install": app])
        try? data?.write(to: keyboardURL, options: .atomic)
    }

    /// The keyboard was set up (it ran with Full Access) but hasn't run with it since this install of the app:
    /// it may have lost Full Access in the update (the app shows how to check). Read by the app.
    static var keyboardNeedsCheck: Bool {
        guard keyboardReady else { return false }
        let json = (try? Data(contentsOf: keyboardURL)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        return json?["install"] as? String != Bundle.main.bundleURL.path
    }

    static var keyboardReady: Bool { FileManager.default.fileExists(atPath: keyboardURL.path) }

    /// When the Hovir keyboard last came up with Full Access (it marks each appearance): the tour sees it switched to.
    static var keyboardSeen: Date? {
        let json = (try? Data(contentsOf: keyboardURL)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        return (json?["seen"] as? Double).map(Date.init(timeIntervalSince1970:))
    }

    // Recognition language, shared so the app's Settings and the keyboard's picker are one setting.
    // "" = automatic (Ukrainian + English). A file, like state.json, because cross-process defaults lag.
    private static var langsURL: URL { stateURL.deletingLastPathComponent().appendingPathComponent("langs.txt") }

    static var langs: String {
        get {
            // never chosen: Automatic (Ukrainian and English, told apart as you speak)
            guard let v = try? String(contentsOf: langsURL, encoding: .utf8) else { return "" }
            // a removed choice (ru), or a language whose downloaded model was deleted since: Automatic
            return offeredLanguages.contains { $0.code == v } ? v : ""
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

    /// Every choice: code, short label (keyboard), name in its own language (app). Ukrainian and English come
    /// with the app; the others with their downloaded model (SpeechModel). en-ru-uk also knows Russian; it is
    /// deliberately not offered.
    static let languages: [(code: String, short: String, name: String)] = [
        ("", "Auto", "Automatic"), ("uk", "UA", "Українська"), ("en", "EN", "English"),
        ("es", "ES", "Español"), ("it", "IT", "Italiano"), ("pt", "PT", "Português"),
        ("fr", "FR", "Français"), ("de", "DE", "Deutsch"),
    ]

    /// The choices this iPhone can dictate in now: Auto, Ukrainian, English, and the downloaded languages.
    static var offeredLanguages: [(code: String, short: String, name: String)] {
        languages.filter { $0.code.isEmpty || SpeechModel.model(for: $0.code).isInstalled }
    }

    /// The full keyboard's typing languages, in the order a swipe of the space bar goes through them: Ukrainian,
    /// English, then the downloaded ones (their speech model is here, so they can be dictated too)
    /// Every language the keyboard can type here (Ukrainian, English, the downloaded ones), whatever Multilang has.
    static var typingLanguagesAll: [String] { offeredLanguages.map(\.code).filter { !$0.isEmpty } }

    /// (a keyboard set to Multilang; one set to a language keeps it). Only those chosen in
    /// Settings › Keyboard › Languages; never none.
    static var typingLanguages: [String] {
        let all = offeredLanguages.map(\.code).filter { !$0.isEmpty }
        let chosen = keyboardLanguages ?? Set(defaultKeyboardLanguages(preferred: Locale.preferredLanguages, offered: all))
        let some = all.filter(chosen.contains)
        return some.isEmpty ? all : some
    }

    /// Never chosen: English and the iPhone's language (a Russian iPhone: Ukrainian, as the app); an English
    /// iPhone, English only; a language that isn't here yet (or that Hovir doesn't type): English only. Order: the
    /// local language first, as the space bar's swipe goes.
    static func defaultKeyboardLanguages(preferred: [String], offered: [String]) -> [String] {
        let first = preferred.first.map { Locale(identifier: $0).language.languageCode?.identifier ?? $0 } ?? "en"
        let local = first == "ru" ? "uk" : first
        guard local != "en", offered.contains(local) else { return ["en"] }
        return [local, "en"]
    }

    /// The iPhone's own language when Hovir dictates it only after a download (Spanish, Italian, Portuguese, French,
    /// German): offered on the welcome tour's first page. nil for Ukrainian and English (with the app), Russian
    /// (Ukrainian), or a language Hovir doesn't speak.
    static func downloadableLocalLanguage(preferred: [String]) -> String? {
        let first = preferred.first.map { Locale(identifier: $0).language.languageCode?.identifier ?? $0 } ?? "en"
        guard SpeechModel.allCases.contains(where: { !$0.bundled && $0.languages.contains(first) }),
              !SpeechModel.enRuUk.languages.contains(first) else { return nil }
        return first
    }

    /// The welcome tour offers the Ukrainian voice (Holos) only in Ukraine or with Ukrainian among the iPhone's
    /// languages; for anyone else it's a download they don't need (it stays in Settings › Voice).
    static func offersUkrainianVoice(region: String?, preferred: [String]) -> Bool {
        region == "UA" || preferred.contains { Locale(identifier: $0).language.languageCode?.identifier == "uk" }
    }

    /// The enhanced voices the tour offers, by where the iPhone is: Ukrainian (HolosTTS) as above, English (Kokoro,
    /// whose voices are American) in the US: ticked on the tour's voices page (tourVoicesTicked).
    /// The tour's voices page offers every voice: the Ukrainian one, the English one and the Natural Voice ("natural",
    /// the other languages, `natural`: the languages it reads). Ticked to begin with: the enhanced ones for this
    /// iPhone (as above), and the Natural Voice when the iPhone's own language is one only it reads.
    static func tourVoicesTicked(region: String?, preferred: [String], natural: Set<String>) -> Set<String> {
        var out = Set(enhancedVoicesOffered(region: region, preferred: preferred))
        // the iPhone's language, or the country's, one only the Natural Voice reads
        let first = preferred.first.flatMap { Locale(identifier: $0).language.languageCode?.identifier }
        for l in [first, regionLanguage(region)] {
            if let l, l != "en", l != "uk", natural.contains(l) { out.insert("natural") }
        }
        return out
    }

    /// A country's main language ("FR" → "fr", "UA" → "uk"), from Unicode's likely subtags.
    static func regionLanguage(_ region: String?) -> String? {
        guard let region else { return nil }
        return Locale.Language(identifier: "und-\(region)").maximalIdentifier.split(separator: "-").first.map(String.init)
    }

    /// The two languages the tour's Natural Voice row names: the country's first, when the voice reads it, then
    /// Spanish and French.
    static func tourNaturalLanguages(region: String?, natural: Set<String>) -> [String] {
        var out: [String] = []
        if let l = regionLanguage(region), l != "en", l != "uk", natural.contains(l) { out.append(l) }
        for l in ["es", "fr"] where !out.contains(l) { out.append(l) }
        return Array(out.prefix(2))
    }

    /// The tour's voices in order: the one for the country the iPhone is in (its main language: Ukrainian, English,
    /// or one the Natural Voice reads) first, then the other ticked ones, then the rest.
    static func tourVoiceOrder(region: String?, ticked: Set<String>, natural: Set<String>) -> [String] {
        let all = ["uk", "en", "natural"]
        let local: String? = switch regionLanguage(region) {
        case "uk": "uk"
        case "en": "en"
        case let l? where natural.contains(l): "natural"
        default: nil
        }
        let first = local.map { [$0] } ?? []
        let rest = all.filter { $0 != local }
        return first + rest.filter(ticked.contains) + rest.filter { !ticked.contains($0) }
    }

    static func enhancedVoicesOffered(region: String?, preferred: [String]) -> [String] {
        var out: [String] = []
        if offersUkrainianVoice(region: region, preferred: preferred) { out.append("uk") }
        if region == "US" { out.append("en") }
        return out
    }

    /// The keyboard's languages once a speech model is downloaded: chosen by hand, kept as they are; never chosen,
    /// pinned to the default with the iPhone's own language counted in if it came with this download (English and
    /// it), not the download's other languages (they're switched on in Settings › Keyboard).
    static func keyboardLanguagesAfterDownload(chosen: Set<String>?, preferred: [String], offered: [String],
                                               downloaded: [String]) -> Set<String> {
        if let chosen { return chosen }
        return Set(defaultKeyboardLanguages(preferred: preferred, offered: offered + downloaded))
    }

    /// The language of Hovir Primary / Hovir Secondary ("primary" / "secondary"), chosen in Settings › Keyboard,
    /// or Multilang (multiSlot). A language whose model was deleted since: its default.
    static func keyboardLanguage(slot: String) -> String {
        // Primary: Multilang (what the removed Hovir Multilang keyboard was); Secondary: Ukrainian
        let fallback = slot == "secondary" ? "uk" : multiSlot
        guard let v = try? String(contentsOf: dir.appendingPathComponent("keyboard-\(slot).txt"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines) else { return fallback }
        // "multi": that keyboard works as Multilang (the languages chosen above, swiped on the space bar)
        if v == multiSlot { return v }
        return offeredLanguages.contains { $0.code == v && !v.isEmpty } ? v : fallback
    }

    /// a Primary / Secondary keyboard set to work as Multilang
    static let multiSlot = "multi"

    /// The next choice for a keyboard's language, as a tap on the Voice Only keyboard's tag goes: Multilang, then
    /// each language offered, in order, then Multilang again (a language no longer here: the first)
    static func nextKeyboardLanguage(after current: String, offered: [String]) -> String {
        guard let i = offered.firstIndex(of: current) else { return offered.first ?? multiSlot }
        return i + 1 < offered.count ? offered[i + 1] : multiSlot
    }

    static func setKeyboardLanguage(_ lang: String, slot: String) {
        try? lang.write(to: dir.appendingPathComponent("keyboard-\(slot).txt"), atomically: true, encoding: .utf8)
    }

    private static var keyboardLanguagesURL: URL { dir.appendingPathComponent("keyboard-langs.txt") }

    /// The languages chosen for the multilingual keyboard ("uk,en,es"); nil: never chosen, all of them (a language
    /// downloaded later is then in it too).
    static var keyboardLanguages: Set<String>? {
        get {
            guard let v = try? String(contentsOf: keyboardLanguagesURL, encoding: .utf8) else { return nil }
            return Set(v.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        }
        set {
            guard let newValue else { try? FileManager.default.removeItem(at: keyboardLanguagesURL); return }
            try? newValue.sorted().joined(separator: ",").write(to: keyboardLanguagesURL, atomically: true, encoding: .utf8)
        }
    }

    /// The system dictionary (UITextChecker) for a typing language.
    static func dictionary(for lang: String) -> String {
        ["uk": "uk_UA", "en": "en_US", "es": "es_ES", "it": "it_IT", "pt": "pt_PT", "fr": "fr_FR", "de": "de_DE"][lang] ?? "en_US"
    }

    /// "Español" for "es" (a language's name in itself)
    static func languageName(_ code: String) -> String {
        languages.first { $0.code == code }?.name ?? code
    }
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
    /// its recording (Keep Recordings › Main Screen and Keyboard): a WAV's name in the App Group's kb-audio
    var audio: String? = nil
    /// the kind of field it went into (InputField's raw value), when the field said
    var field: String? = nil
}

/// What kind of field a keyboard dictation went into, from what the field tells the keyboard (its return key, its
/// keyboard type, its content type). iOS never tells a keyboard which app it's in; this is what it does tell. Kept
/// with the entry in History (on this iPhone only). nil: a field that says nothing about itself (a note, most chats).
enum InputField: String, Codable, CaseIterable {
    case message, search, email, web

    /// History's name for it
    var name: String {
        switch self {
        case .message: "Message"
        case .search: "Search"
        case .email: "Email"
        case .web: "Web Address"
        }
    }

    static func of(returnKey: UIReturnKeyType?, keyboard: UIKeyboardType?, content: UITextContentType?) -> InputField? {
        if keyboard == .emailAddress || content == .emailAddress { return .email }
        if keyboard == .URL || content == .URL { return .web }
        // Safari's address bar (search or address) and search fields
        if keyboard == .webSearch { return .search }
        switch returnKey {
        case .search, .google, .yahoo: return .search
        case .send: return .message
        default: return nil
        }
    }
}

/// Settings › Dictation › Word Replacements: a word as it's heard, and what to write instead ("hover" → "Hovir").
struct WordReplacement: Codable, Hashable, Identifiable {
    var id = UUID()
    var from: String
    var to: String
}

extension Bridge {
    private static var replacementsURL: URL {
        groupURL!.appendingPathComponent("replacements.json")
    }

    /// The replacements, in the App Group: the keyboard applies them too.
    static var replacements: [WordReplacement] {
        get { (try? JSONDecoder().decode([WordReplacement].self, from: Data(contentsOf: replacementsURL))) ?? [] }
        set { try? JSONEncoder().encode(newValue).write(to: replacementsURL, options: .atomic) }
    }

    /// The text with each replacement made: whole words or phrases only (not inside a longer word), whatever
    /// their capitals; Cyrillic as Latin.
    static func applyReplacements(_ text: String, _ list: [WordReplacement] = Bridge.replacements) -> String {
        var out = text
        for r in list {
            let from = r.from.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !from.isEmpty else { continue }
            let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: from) + "(?![\\p{L}\\p{N}])"
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out),
                                              withTemplate: NSRegularExpression.escapedTemplate(for: r.to))
        }
        return out
    }
}

/// Settings › Voice Memos › Keep Recordings: whose dictations keep their audio with the text (a voice memo).
enum RecordingScope: String, CaseIterable {
    case off
    /// the main screen's button
    case app
    /// the main screen and the keyboard
    case everywhere
}

extension Bridge {
    /// The keyboard's recordings are kept as History entries: recording from the keyboard with History or Input
    /// History off would keep nothing (Settings asks, then turns them on).
    static func recordingNeedsHistory(_ scope: RecordingScope, history: Bool, inputHistory: Bool) -> Bool {
        scope == .everywhere && !(history && inputHistory)
    }

    /// Input History turned off: the keyboard's recordings stop with it, the main screen's go on.
    static func recordingsWithoutInputHistory(_ scope: RecordingScope) -> RecordingScope {
        scope == .everywhere ? .app : scope
    }
}

extension Bridge {
    private static var dir: URL { groupURL! }
    /// the old single-file queue (read once, for entries an older keyboard left)
    private static var queueURL: URL { dir.appendingPathComponent("history-queue.json") }
    private static var translateURL: URL { dir.appendingPathComponent("translate.txt") }

    private static var recordingsURL: URL { dir.appendingPathComponent("recordings.txt") }

    /// Keep Recordings (off by default): in the App Group, the keyboard reads it too.
    static var recordings: RecordingScope {
        get { (try? String(contentsOf: recordingsURL, encoding: .utf8)).flatMap(RecordingScope.init) ?? .off }
        set { try? newValue.rawValue.write(to: recordingsURL, atomically: true, encoding: .utf8) }
    }

    /// The keyboard's recordings until the app files them (WAV, 16 kHz mono 16-bit).
    static var keyboardAudioDir: URL { dir.appendingPathComponent("kb-audio", isDirectory: true) }

    /// the keyboard's dictations waiting for the app: one file each (HistoryQueue)
    private static var historyQueue: HistoryQueue {
        HistoryQueue(dir: dir.appendingPathComponent("history-queue", isDirectory: true), legacy: queueURL)
    }

    static func queueHistory(_ item: QueuedDictation) { try? historyQueue.add(item) }

    /// Reads and clears the queue.
    static func takeQueuedHistory() -> [QueuedDictation] { historyQueue.take() }

    /// Two-way live translation, shared by the app and the keyboard: "" = off, else a pair id ("uk-en").
    /// Each phrase is translated from the language it was spoken in to the other side of the pair.
    static var translatePair: String {
        get {
            let v = (try? String(contentsOf: translateURL, encoding: .utf8)) ?? ""
            return translatePairs.contains { $0.id == v } ? v : ""
        }
        set { try? newValue.write(to: translateURL, atomically: true, encoding: .utf8) }
    }

    /// Every pair. Both languages in one speech model: Ukrainian ⇄ English (inside the app), English ⇄ Spanish /
    /// Italian / Portuguese, French ⇄ German. In two models (Ukrainian ⇄ Portuguese, English ⇄ French…): tinylid
    /// tells which side is speaking and that side's model hears the phrase (LanguageDetection).
    static let allTranslatePairs: [(id: String, label: String, name: String)] = [
        ("uk-en", "UA ⇄ EN", "Українська ⇄ English"),
        ("uk-es", "UA ⇄ ES", "Українська ⇄ Español"),
        ("uk-it", "UA ⇄ IT", "Українська ⇄ Italiano"),
        ("uk-pt", "UA ⇄ PT", "Українська ⇄ Português"),
        ("uk-fr", "UA ⇄ FR", "Українська ⇄ Français"),
        ("uk-de", "UA ⇄ DE", "Українська ⇄ Deutsch"),
        ("en-es", "EN ⇄ ES", "English ⇄ Español"),
        ("en-it", "EN ⇄ IT", "English ⇄ Italiano"),
        ("en-pt", "EN ⇄ PT", "English ⇄ Português"),
        ("en-fr", "EN ⇄ FR", "English ⇄ Français"),
        ("en-de", "EN ⇄ DE", "English ⇄ Deutsch"),
        ("fr-de", "FR ⇄ DE", "Français ⇄ Deutsch"),
    ]

    /// The pairs this iPhone can translate now: the speech model (or each side's model) is here.
    static var translatePairs: [(id: String, label: String, name: String)] {
        allTranslatePairs.filter { p in
            let l = pairLangs(p.id)
            if let shared = SpeechModel.model(forAll: l) { return shared.isInstalled }
            return l.allSatisfy { SpeechModel.model(for: $0).isInstalled }
        }
    }

    static func pairLangs(_ pair: String) -> [String] { pair.split(separator: "-").map(String.init) }

    /// From/to for one phrase. A pair with Ukrainian: by the script (Cyrillic is Ukrainian; exact). Other pairs:
    /// by the recognizer's language (one model per side, or the shared model's own guess).
    static func direction(text: String, detected: String, pair: String) -> (from: String, to: String)? {
        let langs = pairLangs(pair)
        guard langs.count == 2 else { return nil }
        let cyrillic = text.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) }
        let from: String
        if langs.contains("uk") { from = cyrillic ? "uk" : langs.first { $0 != "uk" }! }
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
    private static var predictionsOffURL: URL { dir.appendingPathComponent("predictions-off") }

    /// The full keyboard's next-word suggestions (on unless turned off in the app's Settings).
    static var keyboardPredictions: Bool {
        get { !FileManager.default.fileExists(atPath: predictionsOffURL.path) }
        set {
            if newValue { try? FileManager.default.removeItem(at: predictionsOffURL) }
            else { FileManager.default.createFile(atPath: predictionsOffURL.path, contents: Data()) }
        }
    }

    /// What the keyboard learned about which words this user types after which (NextWordMemory): in the App Group,
    /// so both Hovir keyboards share it and Settings can forget it. It never leaves the phone.
    static var nextWordMemoryURL: URL { dir.appendingPathComponent("next-words.json") }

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
    private static var hapticsOnURL: URL { dir.appendingPathComponent("haptics-on") }

    private static var keyboardHistoryOnURL: URL { dir.appendingPathComponent("keyboard-history-on") }

    /// Whether what's dictated through the keyboard goes into History (Settings › History › Input History; off by
    /// default: what's typed in other apps stays there unless asked). Off: the keyboard doesn't even queue it, and the
    /// app doesn't file it. (Was on by default, kept as "keyboard-history-off"; that file is no longer read.)
    static var keyboardHistory: Bool {
        get { FileManager.default.fileExists(atPath: keyboardHistoryOnURL.path) }
        set {
            if newValue { FileManager.default.createFile(atPath: keyboardHistoryOnURL.path, contents: Data()) }
            else { try? FileManager.default.removeItem(at: keyboardHistoryOnURL) }
        }
    }

    private static var glassKeysURL: URL { dir.appendingPathComponent("keys-glass") }

    /// The keyboards' keys: flat, as iOS's own (the default), or Liquid Glass (a sheen and a light rim, rounder).
    /// Not offered in Settings (kept for later; HOVIR_KEYS sets it in Debug builds).
    static var keyboardClassicKeys: Bool {
        get { !FileManager.default.fileExists(atPath: glassKeysURL.path) }
        set {
            if newValue { try? FileManager.default.removeItem(at: glassKeysURL) }
            else { FileManager.default.createFile(atPath: glassKeysURL.path, contents: Data()) }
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

    private static var keyboardMicURL: URL { dir.appendingPathComponent("keyboard-mic.txt") }
    private static var keyboardStayReadyURL: URL { dir.appendingPathComponent("keyboard-stay-ready.txt") }

    /// Settings › Keyboard › Microphone: how the keyboard's mic starts (KeyboardMic).
    static var keyboardMic: KeyboardMic {
        get { KeyboardMic(rawValue: (try? String(contentsOf: keyboardMicURL, encoding: .utf8)) ?? "") ?? .standard }
        set { try? newValue.rawValue.write(to: keyboardMicURL, atomically: true, encoding: .utf8) }
    }

    /// With Music: minutes the app's mic session stays open in the background after the last dictation.
    static var keyboardStayReady: Int {
        get { KeyboardSession.valid((try? String(contentsOf: keyboardStayReadyURL, encoding: .utf8)).flatMap { Int($0) } ?? 0) }
        set { try? String(KeyboardSession.valid(newValue)).write(to: keyboardStayReadyURL, atomically: true, encoding: .utf8) }
    }

    /// minutes the app keeps its session for the keyboard (0: it doesn't)
    static var keyboardSessionMinutes: Int { KeyboardSession.minutes(mic: keyboardMic, stayReady: keyboardStayReady) }

    private static var keyboardFieldURL: URL { dir.appendingPathComponent("keyboard-field.txt") }

    /// The kind of field the keyboard's mic was last tapped in (InputField's raw value; "": it didn't say), written
    /// at each tap; the app reads it for keyboard utterances, as their language.
    static var keyboardField: InputField? {
        get { (try? String(contentsOf: keyboardFieldURL, encoding: .utf8)).flatMap { InputField(rawValue: $0) } }
        set { try? (newValue?.rawValue ?? "").write(to: keyboardFieldURL, atomically: true, encoding: .utf8) }
    }

    private static var keyboardDictationLangURL: URL { dir.appendingPathComponent("keyboard-dictation-lang.txt") }

    /// The language the keyboard's mic dictates in: the full layout's UA/EN key ("uk" / "en"), written at each
    /// mic tap; "" (voice layout) = the language chosen in the app. The app reads it for keyboard utterances.
    static var keyboardDictationLang: String {
        get { ((try? String(contentsOf: keyboardDictationLangURL, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        set { try? newValue.write(to: keyboardDictationLangURL, atomically: true, encoding: .utf8) }
    }
}

extension String {
    /// This English interface string in the user's language (the target's Localizable string catalog), for text
    /// built in code; SwiftUI literals (Text("…"), Button("…")) are looked up by themselves.
    var localized: String { NSLocalizedString(self, comment: "") }
}

/// Settings › Keyboard › Microphone: how the keyboard's mic starts.
/// - standard: the keyboard records by itself (WebKit). Its recording session is asked for as the keyboard appears
///   when nothing else plays (the first press ~70 ms), at the press when another app plays (its music goes on until
///   then; the press takes 2-3 s with AirPods, iOS stopping the music and handing the mic over).
/// - instant: the mic itself opened as the keyboard appears and kept open while it's up (nothing recorded until the
///   press): the press starts at once (~0.02 s), but music stops and iOS's mic indicator shows as the keyboard appears.
/// - withMusic: the keyboard dictates through the app's mic session, which mixes with music (WebKit's can't be made
///   to, nor the music resumed after: measured with AirPods, App/Debug/SessionMusicTest.swift). The app opens its
///   session whenever it's in front and keeps it in the background for keyboardStayReady minutes after the last
///   dictation; its Live Activity and iOS's mic indicator show meanwhile. Without an open session, as standard.
enum KeyboardMic: String, CaseIterable {
    case standard, instant, withMusic

    var name: String {
        switch self {
        case .standard: "Standard".localized
        case .instant: "Instant".localized
        case .withMusic: "With Music".localized
        }
    }

    /// when the mic starts and how fast, in plain words. Measured on an iPhone 16 Pro (kb-timing.log): Standard's
    /// first press after the keyboard appears 0.07 s, a later fresh mic ~0.2 s, with AirPods ~0.8 s, with music in
    /// AirPods 0.85-2.8 s; a mic already open (Instant) ~0.02 s
    var speed: String {
        switch self {
        case .standard: "Mic starts when you press. Usually at once, sometimes about 1 s, with music up to 3 s.".localized
        case .instant: "Mic starts with the keyboard, as it opens, not at the press. Recording begins at once.".localized
        case .withMusic: "The Hovir app records for the keyboard. Starts in about 0.1 s, music keeps playing.".localized
        }
    }

    /// what it costs
    var drawback: String {
        switch self {
        case .standard: "Music pauses and doesn't resume on its own.".localized
        case .instant: "While the keyboard is open, music is paused and the mic indicator is on.".localized
        case .withMusic: "Open Hovir first. Its Live Activity and the mic indicator show while it's ready.".localized
        }
    }

    var symbol: String {
        switch self {
        case .standard: "mic.fill"
        case .instant: "bolt.fill"
        case .withMusic: "music.note"
        }
    }
}

enum KeyboardSession {
    /// minutes offered for With Music
    static let durations = [5, 15, 60]

    static func valid(_ minutes: Int) -> Int { durations.contains(minutes) ? minutes : 15 }

    /// minutes the app keeps its session open for the keyboard (0: it doesn't)
    static func minutes(mic: KeyboardMic, stayReady: Int) -> Int { mic == .withMusic ? valid(stayReady) : 0 }

    /// seconds an idle session stays open in the background after its last dictation (not kept: a quick follow-up)
    static func backgroundGrace(minutes: Int) -> TimeInterval { minutes > 0 ? TimeInterval(minutes * 60) : 5 }

    /// whether an idle session ends now
    static func ends(idleFor: TimeInterval, minutes: Int, inFront: Bool) -> Bool {
        !inFront && idleFor > backgroundGrace(minutes: minutes)
    }

    /// whether the keyboard's page asks for its recording session as it loads (else at the press)
    static func preparesAtLoad(mic: KeyboardMic, appSessionOpen: Bool, otherAudioPlaying: Bool) -> Bool {
        if appSessionOpen { return false }  // the press goes to the app; WebKit's session would cut in on it
        return mic == .instant || !otherAudioPlaying
    }

    /// whether the keyboard's page opens the mic as the keyboard appears and keeps it open while it's up (nothing is
    /// recorded until the press: the press then starts in ~0.02 s, with no "Starting…"; iOS's mic indicator shows
    /// the whole time)
    static func keepsMicOpen(mic: KeyboardMic, appSessionOpen: Bool) -> Bool {
        mic == .instant && !appSessionOpen
    }
}
