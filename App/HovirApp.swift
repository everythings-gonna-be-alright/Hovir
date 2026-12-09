import SwiftUI
import os

@main
struct HovirApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    // singletons handed down, not observed here: observed, every change to them (the service's state, each History
    // save) re-ran the whole scene's body
    private let service = DictationService.shared
    private let history = HistoryStore.shared

    init() {
        AppLanguage.apply()  // Russian phone: Ukrainian, before the first string is read
        MemoryRelief.start()  // memory short, or in the background: the speech model, voices and tinylid let go
        #if DEBUG
        // HOVIR_TOUR: show the welcome tour again from its first page (as Settings › Welcome Tour does)
        if ProcessInfo.processInfo.environment["HOVIR_TOUR"] != nil {
            UserDefaults.standard.set(false, forKey: "onboarded")
            UserDefaults.standard.set(0, forKey: "onboardingStep")
            UserDefaults.standard.set(false, forKey: "onboardingOpenedSettings")
        }
        // HOVIR_SKIP_TOUR: as if the tour was done (a fresh install, to measure or screenshot the app itself)
        if ProcessInfo.processInfo.environment["HOVIR_SKIP_TOUR"] != nil { UserDefaults.standard.set(true, forKey: "onboarded") }
        // the keyboard's touch log (App Group) -> Documents, where devicectl can read it
        if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Bridge.appGroup) {
            let src = group.appendingPathComponent("keyboard-touch.log")
            let dst = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("keyboard-touch.log")
            try? FileManager.default.removeItem(at: dst)
            try? FileManager.default.copyItem(at: src, to: dst)
        }
        #endif
        NaturalVoice.clearStaleDownloads()  // no download runs yet at launch
        Speaker.shared.engine = { NaturalVoice.shared.speak($0, lang: $1) }
        Speaker.shared.engineStop = { NaturalVoice.shared.stop() }
        Speaker.shared.engineSpeed = { NaturalVoice.shared.setSpeed($0) }
        DictationService.shared.onFinished = { text, lang, duration, utterance, fromKeyboard, audio, pauses in
            // a recording with no words heard: kept as it is, its text "Voice Memo" ("Keyboard Recording" from the keyboard)
            if text.isEmpty {
                guard let audio else { return }
                let keep = (UserDefaults.standard.object(forKey: "saveHistory") as? Bool ?? true)
                    && (!fromKeyboard || Bridge.keyboardHistory)
                if keep {
                    HistoryStore.shared.add(Dictation.recordingTitle(fromKeyboard: fromKeyboard), lang: lang, duration: duration,
                                            source: fromKeyboard ? .keyboard : .memo, audio: audio,
                                            field: fromKeyboard ? Bridge.keyboardField : nil)
                } else {
                    VoiceMemos.delete(audio)
                }
                return
            }
            Task { @MainActor in
                let feed = PhraseFeed.shared
                let session = feed.session
                // speak as soon as each phrase has its first translation (the mic is already closed here, so the
                // voice isn't transcribed back); proofreading finishes afterwards for the screen and History
                let full = Task { await feed.endUtterance(utterance) }
                if Bridge.speakTranslation, !fromKeyboard {
                    let quick = await feed.translatedPhrases(utterance)
                    let translations = quick.compactMap(\.translation)
                    if !translations.isEmpty {
                        let targets = Set(quick.compactMap(\.target))
                        Speaker.shared.speak(translations.joined(separator: " "), lang: targets.count == 1 ? targets.first : nil)
                    }
                }
                let phrases = await full.value
                // the text is final now: the main screen copies it if asked to (Copy When Finished)
                if !fromKeyboard { NotificationCenter.default.post(name: .hovirDictationFinished, object: nil) }
                #if DEBUG
                for p in phrases {
                    FileHandle.standardError.write(Data("HovirPhrase [\(p.lang)] raw=\(p.raw) | text=\(p.text) | \(p.target ?? "-")=\(p.translation ?? "-")\n".utf8))
                }
                #endif
                let fixed = phrases.map(\.text).filter { !$0.isEmpty }.joined(separator: " ")
                let translations = phrases.compactMap(\.translation)
                let translation = translations.isEmpty ? nil : translations.joined(separator: " ")
                let keep = (UserDefaults.standard.object(forKey: "saveHistory") as? Bool ?? true)
                    && (!fromKeyboard || Bridge.keyboardHistory)  // Settings › Input History
                if keep {
                    // a translated utterance joins its conversation, with its phrases for the bubbles
                    let conversation = !fromKeyboard && phrases.contains { $0.translation != nil }
                    let saved = phrases.filter { !$0.text.isEmpty }.map {
                        SavedPhrase(id: $0.id, text: $0.text, lang: $0.lang, translation: $0.translation, target: $0.target)
                    }
                    // a recording goes with a plain dictation (a conversation is its bubbles)
                    if conversation, let audio { VoiceMemos.delete(audio) }
                    if conversation && saved.isEmpty { return }  // every phrase was removed
                    var said = fixed.isEmpty ? text : fixed
                    // a voice note: in paragraphs, where the speaker paused (the keyboard's text goes into other
                    // apps' fields, kept as it was typed there)
                    if !conversation, !fromKeyboard { said = Paragraphs.format(said, pauses: pauses) }
                    #if DEBUG
                    NSLog("Hovir paragraphs: pauses %@ -> %ld", pauses.map { "\($0.words):\($0.seconds)" }.joined(separator: " "),
                          said.components(separatedBy: "\n\n").count)
                    #endif
                    HistoryStore.shared.add(said, lang: phrases.first?.lang ?? lang,
                                            duration: duration, translation: translation,
                                            session: conversation ? session : nil, phrases: conversation ? saved : nil,
                                            source: fromKeyboard ? .keyboard : .app, audio: conversation ? nil : audio,
                                            field: fromKeyboard ? Bridge.keyboardField : nil)
                } else if let audio {
                    VoiceMemos.delete(audio)   // History is off: nothing is kept
                }
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                #if DEBUG
                // HOVIR_TTS_TEST=1: speak a sample at launch (device debugging without taps)
                #if targetEnvironment(simulator)
                // HOVIR_DEMO_HISTORY=1 (simulator only): a sample conversation in History
                .task {
                    guard ProcessInfo.processInfo.environment["HOVIR_DEMO_HISTORY"] != nil else { return }
                    history.clear()
                    let today = Calendar.current.startOfDay(for: Date())
                    // =uk, es, it, pt, fr, de: the same History in that language (1 or en: English)
                    let lang = ProcessInfo.processInfo.environment["HOVIR_DEMO_HISTORY"].flatMap { DemoContent.all[$0] != nil ? $0 : nil } ?? "en"
                    let demo = DemoContent.of(lang)
                    history.add(demo.reminder.0, lang: lang, duration: 6, translation: demo.reminder.1,
                                date: today.addingTimeInterval(8 * 3600 + 20 * 60))
                    history.add(demo.notes[0], lang: lang, duration: 3,
                                date: today.addingTimeInterval(-86400 + 19 * 3600 + 5 * 60), source: .app)
                    history.add(demo.keyboardNote, lang: lang, duration: 2,
                                date: today.addingTimeInterval(9 * 3600 + 40 * 60), source: .keyboard, field: .message)
                    for d in 2...14 {
                        history.add(demo.notes[d % demo.notes.count], lang: lang, duration: Double(3 + d % 5),
                                    date: today.addingTimeInterval(Double(-86400 * d + 10 * 3600)),
                                    source: d % 3 == 0 ? .keyboard : .app)
                    }
                    // a saved article and a transcribed voice message (Listen and Transcribe, 1.2+)
                    history.add(demo.article.joined(separator: "\n\n"), lang: lang, duration: 0,
                                date: today.addingTimeInterval(7 * 3600 + 45 * 60), source: .web,
                                url: nil)
                    history.add(demo.voiceMessage, lang: lang, duration: 9, date: today.addingTimeInterval(8 * 3600 + 5 * 60), source: .file)
                    let s = UUID(), t0 = today.addingTimeInterval(9 * 3600 + 12 * 60)
                    func sp(_ t: String, _ l: String, _ tr: String, _ to: String) -> SavedPhrase {
                        SavedPhrase(id: UUID(), text: t, lang: l, translation: tr, target: to)
                    }
                    let first = demo.talk[0].1
                    // each phrase translated into the other side (the first speaker's language, or English)
                    let turns = demo.talk.map { sp($0.0, $0.1, $0.2, $0.1 == first ? "en" : first) }
                    for (i, p) in turns.enumerated() {
                        history.add(p.text, lang: p.lang, duration: 3, translation: p.translation,
                                    date: t0.addingTimeInterval(Double(i) * 70), session: s, phrases: [p])
                    }
                    // HOVIR_HISTORY_GROUPS=1: two sample groups with the first entries in them (never saved)
                    if ProcessInfo.processInfo.environment["HOVIR_HISTORY_GROUPS"] != nil {
                        var ids: [UUID] = []
                        for d in history.items { let id = d.session ?? d.id; if !ids.contains(id) { ids.append(id) } }
                        HistoryGroups.shared.demo(entries: ids)
                    }
                }
                #endif
                // HOVIR_SHOTS=empty: the main screen as on first launch (no translation, nothing said)
                .task {
                    if ProcessInfo.processInfo.environment["HOVIR_SHOTS"] == "empty" {
                        service.translatePair = ""
                        PhraseFeed.shared.clear()
                    }
                    // HOVIR_DEMO_LANG: the page's language on the language button (when it's here)
                    if ProcessInfo.processInfo.environment["HOVIR_SHOTS"] != nil,
                       let l = ProcessInfo.processInfo.environment["HOVIR_DEMO_LANG"],
                       Bridge.offeredLanguages.contains(where: { $0.code == l }) {
                        service.langs = l
                    }
                }
                .task {
                    guard let kind = ProcessInfo.processInfo.environment["HOVIR_DEMO_FEED"] else { return }
                    // =1, en, uk: Ukrainian ⇄ English; =es, it, pt, fr, de: that language ⇄ English
                    let lang = DemoContent.all[kind] != nil && kind != "en" && kind != "uk" ? kind : nil
                    service.translatePair = kind.hasPrefix("plain") ? "" : lang.map { "en-\($0)" } ?? "uk-en"
                    try? await Task.sleep(for: .seconds(1))  // after the pair change has retranslated the (empty) feed
                    PhraseFeed.shared.demo(plain: kind.hasPrefix("plain"), ukrainian: kind == "plain-uk", lang: lang ?? "en")
                }
                // HOVIR_MEMORY_WARNING / HOVIR_MEMORY_TEST: MemoryRelief checked (App/Debug/MemoryTest.swift)
                .task { await MemoryTest.run() }
                // HOVIR_AUDIO_RESET: iOS's audio service restart handled (App/Debug/AudioResetTest.swift)
                .task { await AudioResetTest.run() }
                .task {
                    guard ProcessInfo.processInfo.environment["HOVIR_TTS_TEST"] != nil else { return }
                    try? await Task.sleep(for: .seconds(2))
                    FileHandle.standardError.write(Data("HovirTTS test: status \(NaturalVoice.shared.status) ready \(NaturalVoice.shared.ready)\n".utf8))
                    Speaker.shared.speak("Привіт! Я перекладаю те, що ви кажете.", lang: "uk")
                    try? await Task.sleep(for: .seconds(10))
                    Speaker.shared.speak("Please call me back tomorrow morning. I will be in the office after nine.", lang: "en")
                }
                #endif
                .environmentObject(service)
                .environmentObject(history)
                // hovir://start?listen=1 comes from the keyboard's mic key when no session is open
                .onOpenURL { url in
                    // a voice message or recording shared from another app (Share › Hovir, Open in Hovir)
                    if url.isFileURL { FileTranscriber.shared.open(url); return }
                    // the Share extension left a link or a file in the inbox
                    if url == SharedInbox.openURL { Incoming.shared.takeInbox(); return }
                    guard url.scheme == Bridge.urlScheme, url.host == "start" else { return }
                    let listen = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                        .queryItems?.contains { $0.name == "listen" && $0.value == "1" } ?? false
                    service.startSession(listen: listen)
                }
        }
    }
}

enum AppTab: Int, Hashable { case dictate, history, settings }

struct RootView: View {
    @EnvironmentObject private var service: DictationService
    @ObservedObject private var transcriber = FileTranscriber.shared
    @ObservedObject private var incoming = Incoming.shared
    @ObservedObject private var queue = ListeningQueue.shared
    @ObservedObject private var nowPlaying = NowPlaying.shared
    @ObservedObject private var memo = MemoRecorder.shared
    /// the light the tabs and Settings' pages share, its colour faded (1 s) to each one's as it comes into view
    // held, not observed: the root reads nothing of it, and observed, each of its changes (three at every tab switch:
    // its colour, its fade, the main screen's light laid over) re-ran the root and every screen with it
    @State private var backdrop = SettingsBackdrop()
    /// switches tabs for the screens (the main screen's download island opens Settings)
    @State private var router = TabRouter()
    #if DEBUG
    @State private var debugRewrite: String?
    #endif
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("onboarded") private var onboarded = false
    /// DEBUG: HOVIR_ONBOARD_STEP shows onboarding (simulator screenshots of its steps)
    private static var forceOnboarding: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["HOVIR_ONBOARD_STEP"] != nil
        #else
        false
        #endif
    }
    /// the tab left last: the new one slides in from its side
    @State private var tabFrom: AppTab?
    @State private var tab: AppTab = {
        #if DEBUG
        // HOVIR_TAB=settings|history: open on that tab (simulator screenshots)
        switch ProcessInfo.processInfo.environment["HOVIR_TAB"] {
        case "settings": return .settings
        case "history": return .history
        default: break
        }
        #endif
        return .dictate
    }()

    var body: some View {
        #if DEBUG
        // HOVIR_KB_PREVIEW=1: a focused text field, to look at the keyboard in the simulator
        if ProcessInfo.processInfo.environment["HOVIR_KB_PREVIEW"] != nil {
            KeyboardPreviewField()
        } else {
            tabs
        }
        #else
        tabs
        #endif
    }

    private func go(_ new: AppTab) {
        guard new != tab else { return }
        tabFrom = tab
        tab = new
    }

    /// the side a tab's screen comes in from: the right when the tab left was to its left, and the other way
    /// (0: no tab left yet, the app opening: down from above)
    private func edge(_ t: AppTab) -> CGFloat {
        guard let tabFrom else { return 0 }
        return tabFrom.rawValue < t.rawValue ? 1 : -1
    }

    /// the three tabs, sharing one light (split from `tabs`: one expression too long to type-check)
    private var tabView: some View {
        TabView(selection: Binding(get: { tab }, set: go)) {
            // the screens keep the app's accent (swipe actions, toggles, links); only the tab bar is white
            Tab("Dictate", systemImage: "waveform", value: .dictate) {
                DictateView(tabs: router).equatable().tint(Color("AccentColor")).tabEntrance(tab == .dictate, from: edge(.dictate))
            }
            Tab("History", systemImage: "clock.arrow.circlepath", value: .history) {
                // high contrast: pure black in dark mode, pure white in light mode
                HistoryView().equatable().tint(Color("AccentColor")).tabEntrance(tab == .history, from: edge(.history), light: true)
            }
            Tab("Settings", systemImage: "gearshape", value: .settings) {
                SettingsView().equatable().tint(Color("AccentColor")).tabEntrance(tab == .settings, from: edge(.settings), light: true)
            }
        }
        .environment(\.settingsBackdrop, backdrop)
        .onAppear { router.go = { go($0) } }
    }

    private var tabs: some View {
        tabView
        // the selected tab in white (black in light mode): blue was lost in the blue light behind the controls
        .tint(.primary)
        // something reading with its player swiped down: a Liquid Glass mini player above the tab bar
        .miniPlayer(nowPlaying)
        #if DEBUG
        .modifier(FakeFoldMark())  // HOVIR_FAKE_FOLD: where the pretend fold runs
        // HOVIR_TAB_LATER=settings|history: switch to that tab after 4 s, as a tap would (a first opening, to record)
        .task {
            // HOVIR_TABS=settings,dictate,settings: through those tabs, 2 s apart, from 4 s after launch (switches to
            // record or screenshot)
            if let list = ProcessInfo.processInfo.environment["HOVIR_TABS"] {
                try? await Task.sleep(for: .seconds(4))
                for name in list.split(separator: ",") {
                    go(name == "history" ? .history : name == "settings" ? .settings : .dictate)
                    try? await Task.sleep(for: .seconds(2))
                }
                return
            }
            guard let later = ProcessInfo.processInfo.environment["HOVIR_TAB_LATER"] else { return }
            try? await Task.sleep(for: .seconds(4))
            go(later == "history" ? .history : .settings)
        }
        #endif
        // the tab bar always stays full size (shrinking it to one button on scroll hid the other tabs)
        #if DEBUG
        .task {
            // diagnostics: memory warnings (with what's left), so a silent termination can be told apart
            NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
                NSLog("Hovir diag: MEMORY WARNING, %d MB left", os_proc_available_memory() / 1_048_576)
            }
            if ProcessInfo.processInfo.environment["HOVIR_MEMLOG"] != nil {
                while !Task.isCancelled {
                    NSLog("Hovir diag: %d MB left", os_proc_available_memory() / 1_048_576)
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        }
        .onChange(of: scenePhase) { NSLog("Hovir diag: scene %@", String(describing: scenePhase)) }
        // HOVIR_WEBMIC_BENCH=1: time WebKit's mic start under several settings (tuning the keyboard); =cold: a fresh page's first press
        .task {
            guard ProcessInfo.processInfo.environment["HOVIR_WEBMIC_BENCH"] != nil else { return }
            try? await Task.sleep(for: .seconds(1))
            let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
            if ProcessInfo.processInfo.environment["HOVIR_WEBMIC_BENCH"] == "cold" { WebMicColdBench.start(in: window) } else { WebMicBench.start(in: window) }
        }
        // HOVIR_SESSION_TEST=1: which way of opening the app's mic session leaves another app's music playing
        .task {
            guard ProcessInfo.processInfo.environment["HOVIR_SESSION_TEST"] != nil else { return }
            try? await Task.sleep(for: .seconds(1))
            SessionMusicTest.start()
        }
        // the keyboard's mic timing log (App Group) copied to Documents, where devicectl can read it
        .task {
            if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Bridge.appGroup) {
                let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                try? FileManager.default.removeItem(at: docs.appendingPathComponent("kb-timing.log"))
                try? FileManager.default.copyItem(at: group.appendingPathComponent("kb-timing.log"),
                                                  to: docs.appendingPathComponent("kb-timing.log"))
            }
        }
        #endif
        .onChange(of: scenePhase) {
            // the mic session is kept ready only while the app is in front
            if scenePhase == .background { service.coolDown() }
            // reading a page with the screen about to lock: the voice must leave the GPU first
            if scenePhase != .active { BackgroundPlayback.shared.leavingForeground() }
            guard scenePhase == .active else { return }
            service.prewarm()
            service.holdForKeyboard()  // Keep Music Playing: the session open for the keyboard
            service.reloadLangs()
            NaturalVoice.shared.preload()
            HistoryStore.shared.importFromKeyboard()
            incoming.takeInbox()
        }
        // dictating from another tab (or the keyboard) shows a mini "now listening" bar, like a mini player
        // a voice memo being recorded (History's button, the app icon's menu)
        .sheet(isPresented: Binding(get: { memo.presenting }, set: { if !$0 { memo.cancel() } })) {
            MemoRecorderSheet().presentationDetents([.medium])
        }
        // a Siri / Shortcuts action (dictate, translate) wants the Dictate tab
        .onReceive(NotificationCenter.default.publisher(for: .hovirShowDictate)) { _ in go(.dictate) }
        .onReceive(NotificationCenter.default.publisher(for: .hovirShowHistory)) { _ in go(.history) }
        .bottomAccessory(isEnabled: service.state == .listening && tab != .dictate && !nowPlaying.makingRoom) {
            ListeningAccessory()
        }
        .fullScreenCover(isPresented: Binding(get: { !onboarded || Self.forceOnboarding },
                                              set: { onboarded = !$0 })) {
            OnboardingView {
                // closes without the slide-down (e.g. while the user is in Settings, or right on return)
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { onboarded = true }
            }
        }
        // an audio file being transcribed (shared from another app, or imported in History)
        .sheet(isPresented: Binding(get: { transcriber.phase != nil }, set: { if !$0 { transcriber.phase = nil } })) {
            TranscribeSheet()
        }
        // Listen & Translate: what's being read (a page or text shared from any app, or a History entry), in the
        // full player; swiped down it keeps reading under the mini player (tabs), Done stops it
        .sheet(isPresented: Binding(get: { nowPlaying.expanded && nowPlaying.model != nil },
                                    set: { if !$0 { nowPlaying.expanded = false } })) {
            if let model = nowPlaying.model {
                ListenView(model: model)
                    .id(ObjectIdentifier(model))
                    // large screens (iPhone Duo unfolded): the full-height page, not a small card in the middle
                    .presentationSizing(.page)
                    // our own grab handle, a little lower than the system's (which can't be moved)
                    .presentationDragIndicator(.hidden)
                    .overlay(alignment: .top) {
                        Capsule()
                            .fill(Color.secondary.opacity(0.5))
                            .frame(width: 40, height: 5)
                            .padding(.top, 10)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
            }
        }
        #if DEBUG
        // HOVIR_DOWNLOAD_MODEL=en-es-it-pt|fr-de: download that language group's speech model (simulator tests)
        .task {
            if let name = ProcessInfo.processInfo.environment["HOVIR_DOWNLOAD_MODEL"], let m = SpeechModel(rawValue: name) {
                SpeechModelStore.shared.download(m)
            }
        }
        // HOVIR_DOWNLOAD_VOICES=1: start the Ukrainian voice download (the download island, screenshots)
        .task {
            switch ProcessInfo.processInfo.environment["HOVIR_DOWNLOAD_VOICES"] {
            case "fail": HolosVoice.shared.simulateFailure()
            case .some: HolosVoice.shared.download()
            case nil: break
            }
        }
        // HOVIR_LISTEN=https://…: open Listen on that page (simulator tests)
        .task {
            if let link = ProcessInfo.processInfo.environment["HOVIR_LISTEN"].flatMap(URL.init(string:)) { queue.add(.page(link)) }
            // HOVIR_LISTEN_ARTICLE=en|uk: the sample article in the player (App Store screenshots)
            if let lang = ProcessInfo.processInfo.environment["HOVIR_LISTEN_ARTICLE"] {
                let uk = lang == "uk"
                // en, uk, es, it, pt, fr, de: the sample article in that language
                queue.add(.saved(Dictation(text: DemoContent.of(lang).article.joined(separator: "\n\n"), date: .now,
                                           lang: DemoContent.all[lang] != nil ? lang : "en", duration: 0,
                                           source: .web, url: nil)))
                for t in (uk ? DemoArticle.moreUK : DemoArticle.moreEN) { queue.enqueue(.text(t)) }
            }
            // HOVIR_LISTEN_TEXT="…": open Listen on that text, as if shared (simulator tests)
            // several texts, split by "|||": the first plays, the rest wait in Up Next (auto-advance tests)
            if let text = ProcessInfo.processInfo.environment["HOVIR_LISTEN_TEXT"] {
                for part in text.components(separatedBy: "|||") { queue.add(.text(part)) }
            }
            // HOVIR_LISTEN_MEMO=/path/audio "text": the player on a recording kept with its text (simulator tests)
            if let path = ProcessInfo.processInfo.environment["HOVIR_LISTEN_MEMO"] {
                let name = "memo-debug.m4a"
                try? FileManager.default.createDirectory(at: VoiceMemos.dir, withIntermediateDirectories: true)
                try? FileManager.default.removeItem(at: VoiceMemos.url(name))
                try? FileManager.default.copyItem(at: URL(fileURLWithPath: path), to: VoiceMemos.url(name))
                let text = ProcessInfo.processInfo.environment["HOVIR_MEMO_TEXT"] ?? "A recording."
                nowPlaying.open(.saved(Dictation(text: text, date: .now, lang: "en", duration: 4, source: .memo, audio: name)))
            }
            // HOVIR_MINI: then swipe the player down (the mini player, simulator screenshots)
            if ProcessInfo.processInfo.environment["HOVIR_MINI"] != nil {
                try? await Task.sleep(for: .seconds(2))
                nowPlaying.expanded = false
            }
        }
        // HOVIR_REWRITE="text": open the rewrite screen on that text (simulator tests)
        .sheet(isPresented: Binding(get: { debugRewrite != nil }, set: { if !$0 { debugRewrite = nil } })) {
            RewriteView(original: debugRewrite ?? "")
        }
        .task { debugRewrite = ProcessInfo.processInfo.environment["HOVIR_REWRITE"] }
        // HOVIR_MEMO=1: the voice memo recorder (simulator screenshots)
        .task { if ProcessInfo.processInfo.environment["HOVIR_MEMO"] != nil { try? await Task.sleep(for: .seconds(1)); memo.presenting = true } }
        // HOVIR_TRANSCRIBE=/path/to/audio: transcribe that file on launch (simulator tests)
        .task {
            guard let path = ProcessInfo.processInfo.environment["HOVIR_TRANSCRIBE"] else { return }
            try? await Task.sleep(for: .seconds(1))
            transcriber.open(URL(fileURLWithPath: path))
        }
        #endif
    }
}

private struct ListeningAccessory: View {
    @EnvironmentObject private var service: DictationService
    @ObservedObject private var live = DictationService.shared.live

    var body: some View {
        HStack(spacing: 12) {
            LiveWaveform(levels: live.levels, bars: 10, tint: .live)
                .frame(width: 44, height: 20)
            Text(live.partial.isEmpty ? (live.committed.isEmpty ? "Listening…".localized : live.committed) : live.partial)
                .font(.subheadline)
                .lineLimit(1)
                .truncationMode(.head)
            Spacer(minLength: 0)
            Button("Stop", systemImage: "stop.fill") { service.stopListening() }
                .labelStyle(.iconOnly)
                .foregroundStyle(Color.live)
        }
        .padding(.horizontal, 16)
    }
}

#if DEBUG
private struct KeyboardPreviewField: View {
    /// HOVIR_KB_PREVIEW=<text> starts the field with that text (1 = empty)
    @State private var text: String = {
        let v = ProcessInfo.processInfo.environment["HOVIR_KB_PREVIEW"] ?? ""
        // HOVIR_KB_STATE=recording / finishing: the keyboard drawn in that state (its mic key, the space bar), to
        // look at in the simulator; without it, drawn as it really is
        // HOVIR_KEYS=classic / glass: Settings › Keyboard › Key Style set so (to compare them)
        if let keys = ProcessInfo.processInfo.environment["HOVIR_KEYS"] { Bridge.keyboardClassicKeys = keys == "classic" }
        // HOVIR_KB_LOOK=glow / capsule / words: a design study for the voice keyboard (Keyboard/VoiceLooks.swift)
        if let url = Bridge.groupURL?.appendingPathComponent("kb-voice-look") {
            if let look = ProcessInfo.processInfo.environment["HOVIR_KB_LOOK"] {
                try? Data(look.utf8).write(to: url)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
        if let url = Bridge.groupURL?.appendingPathComponent("kb-preview-state") {
            if let state = ProcessInfo.processInfo.environment["HOVIR_KB_STATE"] {
                try? Data(state.utf8).write(to: url)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
        return v == "1" ? "" : v
    }()
    @FocusState private var focused: Bool

    /// the conversation's language follows the text being written (Cyrillic: Ukrainian), or HOVIR_DEMO_LANG
    private var uk: Bool { text.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) } }
    private var chat: (name: String, status: String, today: String, bubbles: [String], typing: String) {
        DemoContent.of(ProcessInfo.processInfo.environment["HOVIR_DEMO_LANG"] ?? (uk ? "uk" : "en")).chat
    }

    /// A generic chat screen around the keyboard (App Store screenshots: "write anywhere"); not any real app's design.
    var body: some View {
        VStack(spacing: 0) {
            // header: back, the contact, call
            HStack(spacing: 12) {
                Image(systemName: "chevron.left").font(.title3.weight(.semibold)).foregroundStyle(Color.brand)
                Circle()
                    .fill(LinearGradient(colors: [Color(red: 1, green: 0.62, blue: 0.45), Color(red: 0.93, green: 0.36, blue: 0.5)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 40, height: 40)
                    .overlay(Text(verbatim: String(chat.name.prefix(1))).font(.headline).foregroundStyle(.white))
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: chat.name).font(.headline)
                    Text(verbatim: chat.status).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "phone").font(.title3).foregroundStyle(Color.brand)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            Divider()

            // the conversation, newest at the bottom
            VStack(spacing: 8) {
                Spacer(minLength: 0)
                Text(verbatim: chat.today).font(.caption2).foregroundStyle(.secondary).padding(.bottom, 4)
                bubble(chat.bubbles[0], mine: false)
                bubble(chat.bubbles[1], mine: true)
                bubble(chat.bubbles[2], mine: false)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)

            // the message being written (dictated with the Hovir keyboard)
            HStack(alignment: .bottom, spacing: 8) {
                Image(systemName: "plus").font(.title3).foregroundStyle(.secondary).frame(width: 34, height: 34)
                TextField("", text: $text, axis: .vertical)
                    .focused($focused)
                    // HOVIR_KB_PREVIEW=lower: no automatic capital (to see the keyboard's lowercase keys)
                    .textInputAutocapitalization(ProcessInfo.processInfo.environment["HOVIR_KB_PREVIEW"] == "lower" ? .never : .sentences)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.secondary.opacity(0.35)))
                Image(systemName: "arrow.up")
                    .font(.body.weight(.bold)).foregroundStyle(.white)
                    .frame(width: 34, height: 34).background(Color.brand, in: Circle())
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { focused = true } }
    }

    private func bubble(_ text: String, mine: Bool) -> some View {
        HStack {
            if mine { Spacer(minLength: 60) }
            Text(verbatim: text)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .foregroundStyle(mine ? Color.white : Color.primary)
                .background(mine ? Color.brand : Color(uiColor: .secondarySystemBackground),
                            in: .rect(cornerRadius: 18, style: .continuous))
            if !mine { Spacer(minLength: 60) }
        }
    }
}
#endif

#if DEBUG
/// A short article written for the App Store screenshots (no real publication's text).
enum DemoArticle {
    static func text(uk: Bool) -> String { (uk ? ukParts : enParts).joined(separator: "\n\n") }

    static let enParts = [
        "Why songs stay with us longer than lists",
        "Try to recall a shopping list from last week, and most of it is gone. Yet the chorus of a song you heard years ago comes back in a second, word for word.",
        "Melody gives words a shape. Rhythm tells the memory where each line begins and ends, and rhyme hints at the word that comes next.",
        "Teachers have used this for centuries: the alphabet song, multiplication rhymes, the names of the planets set to a tune.",
        "So the next time something has to stick, try saying it out loud, with a beat. Your ears may remember what your eyes forget.",
    ]
    static let ukParts = [
        "Чому пісні памʼятаються довше за списки",
        "Спробуйте пригадати список покупок минулого тижня — більшість уже забулася. А приспів пісні, почутої багато років тому, повертається за секунду, слово в слово.",
        "Мелодія надає словам форму. Ритм підказує памʼяті, де починається й закінчується кожен рядок, а рима натякає на наступне слово.",
        "Учителі користуються цим століттями: пісенька про абетку, віршики про таблицю множення, назви планет під мелодію.",
        "Тож наступного разу, коли щось треба запамʼятати, промовте це вголос і в ритмі. Вуха можуть запамʼятати те, що забудуть очі.",
    ]
    static let moreEN = ["A short history of the night train.", "How bees find their way home."]
    static let moreUK = ["Коротка історія нічних потягів.", "Як бджоли знаходять дорогу додому."]
}
#endif

/// A tab's screen coming in when its tab is picked: it slides in from the side of the tab left (from the right
/// when going right), drawn whole all the way (no fade), instead of the system's instant swap (still with Reduce Motion on).
/// The app opening, the first screen comes from in front of the glass: a little larger and higher, settling into place.
private struct TabEntrance: ViewModifier {
    let selected: Bool
    /// 1: in from the right, -1: from the left, 0: from in front (the app opening)
    let from: CGFloat
    /// the shared light also behind the sliding screen (History, Settings): a page's own is drawn inside its list,
    /// clipped at the list's edge, which left a hard vertical edge and a dark strip mid-slide
    var light = false
    var solid = false
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.settingsBackdrop) private var backdrop
    /// which switch: the preset (its picker, Settings › Developer in Debug builds, is taken out for now; a choice
    /// made there before is ignored)
    private let style = TabAnimation.preset

    func body(content: Content) -> some View {
        let distance: CGFloat = style == .slide ? 56 : style == .light ? 24 : 0
        let away = from == 0 ? CGSize(width: 0, height: -24) : CGSize(width: from * distance, height: 0)
        let shift = shown || reduceMotion ? .zero : away
        content
            // the screen's light stays put, as if shared by the tabs: only what's on it slides (the slide; the light
            // switch moves it along, 24 pt, nothing else to update)
            .environment(\.tabSlide, style == .slide ? shift : .zero)
            .offset(shift)
            .background { if light, let backdrop { SharedLight(backdrop: backdrop, solid: solid) } }
            // the app opening: the screen comes from in front, a little larger, settling down into place
            .scaleEffect(from == 0 && !shown && !reduceMotion ? 1.08 : 1, anchor: .top)
            // a tab's first visit: its screen is made already picked, so no change comes
            .onAppear { if selected && !shown { comeIn() } }
            .onChange(of: selected) {
                guard selected else { return }
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { shown = false }
                comeIn()
            }
    }

    private func comeIn() {
        if from != 0 && style == .none { shown = true; return }
        let animation: Animation = from == 0 ? .smooth(duration: 0.6) : style == .slide ? .smooth(duration: 0.28) : .easeOut(duration: 0.18)
        DispatchQueue.main.async { withAnimation(animation) { shown = true } }
    }
}

/// How a tab's screen comes in: slid 56 pt with its light held still, a light 24 pt nudge, or not at all (the
/// system's switch: the preset, the owner's pick). Slide and Light are kept for later; to compare them, bring back
/// Settings › Developer's Tab Animation picker (Debug builds, `SettingsPicker` on `@AppStorage(key)`) and read
/// the stored choice in `TabEntrance`.
enum TabAnimation: String, CaseIterable {
    case slide, light, none
    static let key = "tabAnimation"
    static let preset = TabAnimation.none
}

extension EnvironmentValues {
    /// how far the tab's screen is slid in (`TabEntrance`): its background moves back by as much, staying put
    @Entry var tabSlide: CGSize = .zero
}

// The tabs' screens take nothing from the root (or one object that stays the same): equal from one of its updates
// to the next, so a tab switch doesn't redraw them all. SwiftUI couldn't tell on its own (each was "@self changed"
// at every update of the root); their own state, observed objects and environment still update them.
extension DictateView: Equatable {
    nonisolated static func == (a: Self, b: Self) -> Bool { true }  // its one input, the router, is the same for the app's life
}
extension HistoryView: Equatable {
    nonisolated static func == (a: Self, b: Self) -> Bool { true }
}
extension SettingsView: Equatable {
    nonisolated static func == (a: Self, b: Self) -> Bool { true }
}

/// Lets a screen switch tabs. One object for the app's life, so a screen holding it compares equal from one update of
/// the root to the next and isn't redrawn for nothing.
final class TabRouter {
    var go: (AppTab) -> Void = { _ in }
}

private struct HeldInPlace: ViewModifier {
    @Environment(\.tabSlide) private var slide
    func body(content: Content) -> some View { content.offset(x: -slide.width, y: -slide.height) }
}

extension View {
    /// Held in place while the tab's screen slides in over it (`TabEntrance`): a background that stays put. Reads the
    /// slide itself, so only it is redrawn as the slide changes, not the screen around it.
    func heldInPlace() -> some View { modifier(HeldInPlace()) }
}

private extension View {
    func tabEntrance(_ selected: Bool, from: CGFloat, light: Bool = false, solid: Bool = false) -> some View {
        modifier(TabEntrance(selected: selected, from: from, light: light, solid: solid))
    }
}
