import SwiftUI

/// The dictation languages to pick from (shared with the keyboard's): Auto, Ukrainian, English and the downloaded ones.
var languageOptions: [(code: String, short: String, name: String)] { Bridge.offeredLanguages }

/// Settings, in Hovir's own look (the parts: SettingsHome.swift): a row per area in flat cards (each saying what
/// it holds and its current value, opening its own page), support, and about (is Hovir set up, the tour, licences).
struct SettingsView: View {
    @EnvironmentObject private var service: DictationService
    @AppStorage("saveHistory") private var saveHistory = true
    @AppStorage("onboarded") private var onboarded = true
    @ObservedObject private var natural = NaturalVoice.shared
    @State private var keyboardReady = Bridge.keyboardReady
    @Environment(\.scenePhase) private var scenePhase
    /// Keep Recordings is on (read again each time Settings shows: it's changed a page deeper)
    @State private var recordingsOn = Bridge.recordings != .off
    #if DEBUG
    @State private var debugTranslation = false
    @State private var debugKeyboard = false
    @State private var debugVoice = false
    @State private var debugDictation = false
    @State private var debugHistory = false
    @State private var debugMemos = false
    @State private var debugPronunciation = false
    #endif

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Space.l) {
                    // is Hovir set up: a block of its own under the title (grey: ready; amber: what's left, and its button)
                    SetupStatusIntro(keyboardReady: keyboardReady)

                    // one card, a row per area: its name and what it's set to (the page itself explains)
                    SettingsCard {
                        link(DictationSettings(), "Dictation", symbol: "waveform.and.mic", color: SettingsTint.blue,
                             value: (languageOptions.first { $0.code == service.langs }?.name ?? "Automatic").localized)
                        SettingsDivider()
                        link(VoiceMemoSettings(), "Recordings", symbol: "recordingtape", color: SettingsTint.red,
                             value: recordingsOn ? "On".localized : "Off".localized)
                        SettingsDivider()
                        link(TranslationSettings(), "Translation", symbol: "translate", color: SettingsTint.green,
                             value: Bridge.speakTranslation ? "Read Aloud".localized : "Text Only".localized)
                        SettingsDivider()
                        link(VoiceSettings(), "Voice", symbol: "person.wave.2.fill", color: SettingsTint.violet,
                             value: natural.status == .installed && natural.enabled
                                ? (NaturalVoice.voices.first { $0.id == natural.voice }?.name ?? "Natural voice".localized)
                                : "Apple voice".localized)
                        SettingsDivider()
                        link(KeyboardSettings(), "Keyboard", symbol: "keyboard.fill", color: SettingsTint.amber,
                             value: Bridge.keyboardLayout.name)
                        SettingsDivider()
                        link(HistorySettings(), "History", symbol: "clock.arrow.trianglehead.counterclockwise.rotate.90",
                             color: SettingsTint.teal, value: saveHistory ? "On".localized : "Off".localized)
                    }

                    TipJarSection(card: true)

                    SettingsSection("About") {
                        // the welcome tour again, from its first page
                        SettingsAction("Welcome Tour", symbol: "hand.wave.fill", color: SettingsTint.grey) {
                            UserDefaults.standard.set(0, forKey: "onboardingStep")
                            onboarded = false
                        }
                        SettingsDivider()
                        NavigationLink { AcknowledgementsView() } label: {
                            SettingsRow(title: "Acknowledgements", symbol: "text.book.closed.fill", color: SettingsTint.grey)
                        }
                        .buttonStyle(SettingsRowPress())
                        SettingsDivider()
                        Link(destination: URL(string: "https://github.com/everythings-gonna-be-alright/hovir/blob/main/PRIVACY.md")!) {
                            SettingsRow(title: "Privacy Policy", symbol: "lock.shield.fill", color: SettingsTint.grey, chevron: false)
                        }
                        .buttonStyle(SettingsRowPress())
                        SettingsDivider()
                        Link(destination: URL(string: "https://github.com/everythings-gonna-be-alright/hovir")!) {
                            SettingsRow(title: "Source Code", symbol: "chevron.left.forwardslash.chevron.right",
                                        color: SettingsTint.grey, chevron: false)
                        }
                        .buttonStyle(SettingsRowPress())
                    } footer: {
                        Text("Hovir \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") · speech recognition by tinyasr · voice by Supertonic")
                            .font(.caption)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(.top, Space.xs)
                    }
                }
                .padding(.horizontal, Space.l)
                .padding(.top, Space.xs)
                .padding(.bottom, Space.xl)
            }
            #if DEBUG
            // HOVIR_SETTINGS=about: opened at the bottom (About)
            .defaultScrollAnchor(ProcessInfo.processInfo.environment["HOVIR_SETTINGS"] == "about" ? .bottom : nil)
            #endif
            .readableColumn()
            .settingsBackground(.grey)
            // the page's title says whose settings these are (App Review 5.2.5); the tab stays "Settings"
            .settingsTitle("Hovir Settings", inIntro: false)
            #if DEBUG
            // HOVIR_SETTINGS=translation|keyboard|voice|dictation|history|memos|pronunciation: open that page (simulator screenshots; with HOVIR_TAB=settings)
            .navigationDestination(isPresented: $debugTranslation) { TranslationSettings() }
            .navigationDestination(isPresented: $debugKeyboard) { KeyboardSettings() }
            .navigationDestination(isPresented: $debugVoice) { VoiceSettings() }
            .navigationDestination(isPresented: $debugDictation) { DictationSettings() }
            .navigationDestination(isPresented: $debugHistory) { HistorySettings() }
            .navigationDestination(isPresented: $debugMemos) { VoiceMemoSettings() }
            .navigationDestination(isPresented: $debugPronunciation) { PronunciationView() }
            .onAppear {
                switch ProcessInfo.processInfo.environment["HOVIR_SETTINGS"] {
                case "translation": debugTranslation = true
                case "keyboard": debugKeyboard = true
                case "voice": debugVoice = true
                case "dictation": debugDictation = true
                case "history": debugHistory = true
                case "memos": debugMemos = true
                case "pronunciation": debugPronunciation = true
                default: break
                }
            }
            #endif
            .onAppear { keyboardReady = Bridge.keyboardReady; recordingsOn = Bridge.recordings != .off; natural.preload() }
            #if DEBUG
            // HOVIR_ONBOARD_NOKB: the setup card as before the keyboard is added (amber; after launch's own check)
            .task {
                guard ProcessInfo.processInfo.environment["HOVIR_ONBOARD_NOKB"] != nil else { return }
                try? await Task.sleep(for: .seconds(1)); keyboardReady = false
            }
            #endif
            .onChange(of: scenePhase) { if scenePhase == .active { keyboardReady = Bridge.keyboardReady } }
        }
    }

    /// A row opening its page.
    private func link<D: View>(_ destination: D, _ title: String, symbol: String, color: Color,
                               value: String) -> some View {
        NavigationLink { destination } label: {
            SettingsRow(title: title, symbol: symbol, color: color) { Text(value) }
        }
        .buttonStyle(SettingsRowPress())
    }
}

/// A storage figure as a row value ("…" while it's measured).
private func bytes(_ n: Int64?) -> String {
    n.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "…"
}

// MARK: pages

/// Dictation: the language it listens for, and fixing misheard words.
private struct DictationSettings: View {
    @EnvironmentObject private var service: DictationService
    @ObservedObject private var proofreader = Proofreader.shared
    @AppStorage("stopAfterSilence") private var stopAfterSilence = 0.0
    @AppStorage("copyWhenFinished") private var copyWhenFinished = false
    @State private var replacementCount = Bridge.replacements.count

    var body: some View {
        SettingsPage("Dictation", area: .blue,
                     intro: .init(symbol: "waveform.and.mic",
                                  text: "How Hovir hears you: the language, when it stops, and fixing what it heard.")) {
            // how it listens: the language, when it stops, what happens to the text
            SettingsCard {
                SettingsPicker("Language", symbol: "globe", selection: $service.langs) {
                    ForEach(languageOptions, id: \.code) { Text($0.name.localized).tag($0.code) }
                }
                SettingsDivider()
                SettingsPicker("Stop After Silence", symbol: "timer", color: SettingsTint.grey, selection: $stopAfterSilence) {
                    Text("Off").tag(0.0)
                    ForEach([3.0, 5.0, 10.0], id: \.self) { t in
                        Text(Duration.seconds(t).formatted(.units(allowed: [.seconds], width: .abbreviated))).tag(t)
                    }
                }
                SettingsDivider()
                SettingsToggle("Copy When Finished", symbol: "doc.on.clipboard.fill", color: SettingsTint.grey, isOn: $copyWhenFinished)
            }

            // fixing what it heard
            SettingsSection("Corrections") {
                SettingsToggle("Fix Mistakes", detail: "Apple Intelligence, on this iPhone", symbol: "wand.and.sparkles",
                               color: SettingsTint.violet, beta: true, isOn: $proofreader.enabled)
                SettingsDivider()
                NavigationLink { WordReplacementsView() } label: {
                    SettingsRow(title: "Word Replacements", detail: "Your fixes for misheard words", symbol: "arrow.trianglehead.swap", color: SettingsTint.grey) {
                        Text(replacementCount == 0 ? "" : "\(replacementCount)")
                    }
                }
                .buttonStyle(SettingsRowPress())
            } footer: {
                // only when it can't work: why
                if proofreader.enabled, let why = proofreader.unavailableReason {
                    Text(why).foregroundStyle(Color.live)
                }
            }

            // more languages to download
            SpeechLanguagesSection(showsHeader: true)
        }
        .onAppear { replacementCount = Bridge.replacements.count }
    }
}

/// Settings › Dictation › Word Replacements: a word as it's heard and what to write instead, added at the top,
/// listed under it (each with its bin, asked first). Whole words, any capitals; in the app and the keyboard.
private struct WordReplacementsView: View {
    @State private var list = Bridge.replacements
    /// the replacement whose bin was tapped, waiting for the confirmation
    @State private var pendingDelete: WordReplacement?
    @State private var heard = ""
    @State private var write = ""
    @FocusState private var focus: Field?
    private enum Field { case heard, write }

    private var canAdd: Bool {
        !heard.trimmingCharacters(in: .whitespaces).isEmpty && !write.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        SettingsPage("Word Replacements", area: .blue) {
            SettingsSection {
                TextField("Heard", text: $heard)
                    .focused($focus, equals: .heard)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .onSubmit { focus = .write }
                    .settingsRow()
                SettingsDivider(inset: 16)
                TextField("Write Instead", text: $write)
                    .focused($focus, equals: .write)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit(add)
                    .settingsRow()
                SettingsDivider(inset: 16)
                SettingsAction("Add", symbol: "plus", action: add)
                    .disabled(!canAdd)
                    .opacity(canAdd ? 1 : 0.5)
            } footer: {
                Text("Whole words, any capitals. For example: heard \u{201C}hover\u{201D}, write \u{201C}Hovir\u{201D}.")
            }
            if !list.isEmpty {
                SettingsSection {
                    ForEach(list) { r in
                        if r.id != list.first?.id { SettingsDivider(inset: 16) }
                        HStack(spacing: 8) {
                            Text(r.from).foregroundStyle(.secondary)
                            Image(systemName: "arrow.right").font(.caption).foregroundStyle(.tertiary)
                            Text(r.to)
                            Spacer(minLength: Space.s)
                            Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = r }
                                .labelStyle(.iconOnly)
                                .foregroundStyle(SettingsTint.red)
                                .buttonStyle(.borderless)
                        }
                        .settingsRow()
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .confirmationDialog("Delete this replacement?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let r = pendingDelete { withAnimation { list.removeAll { $0.id == r.id } }; Bridge.replacements = list }
                pendingDelete = nil
            }
        } message: {
            Text("You can add it again at any time.")
        }
    }

    private func add() {
        guard canAdd else { return }
        let r = WordReplacement(from: heard.trimmingCharacters(in: .whitespaces), to: write.trimmingCharacters(in: .whitespaces))
        // the same word heard again: the new one replaces it
        list.removeAll { $0.from.caseInsensitiveCompare(r.from) == .orderedSame }
        withAnimation { list.insert(r, at: 0) }
        Bridge.replacements = list
        heard = ""; write = ""
        focus = .heard
    }
}

/// Voice Memos: how to record one (hold the main button), and whether dictations keep their recordings too (from the main screen, or
/// the keyboard as well), each a memo in History.
private struct VoiceMemoSettings: View {
    @State private var recordings = Bridge.recordings
    /// where recordings came from last time they were on (turned on again: the same)
    @AppStorage("lastRecordingScope") private var lastScope = RecordingScope.app.rawValue
    @AppStorage("saveHistory") private var saveHistory = true
    /// the keyboard's recordings chosen with History or Input History off: asked first, from the row (or switch) tapped
    @State private var askFromToggle = false
    @State private var askFromChoice = false

    private func set(_ scope: RecordingScope) {
        withAnimation(.smooth) { recordings = scope }
        Bridge.recordings = scope
        if scope != .off { lastScope = scope.rawValue }
    }

    /// set, unless it's the keyboard's recordings and they'd be kept nowhere: then asked first
    private func choose(_ scope: RecordingScope, fromToggle: Bool) {
        guard Bridge.recordingNeedsHistory(scope, history: saveHistory, inputHistory: Bridge.keyboardHistory) else {
            set(scope); return
        }
        if fromToggle { askFromToggle = true } else { askFromChoice = true }
    }

    /// Input History (and History) on, then the keyboard's recordings
    private func turnOnHistoryAndRecord() {
        saveHistory = true
        Bridge.keyboardHistory = true
        set(.everywhere)
    }

    private var askTitle: LocalizedStringKey { saveHistory ? "Turn On Input History?" : "Turn On History?" }
    private var askMessage: LocalizedStringKey {
        saveHistory ? "Keyboard recordings are kept in History, so Input History will be turned on."
                    : "Keyboard recordings are kept in History, so History and Input History will be turned on."
    }

    var body: some View {
        SettingsPage("Recordings", area: .red,
                     intro: .init(symbol: "recordingtape",
                                  text: "Keep your voice with the text, to listen back later. It stays on this iPhone.")) {
            // the one switch: everything else only matters when it's on
            SettingsSection {
                SettingsToggle("Keep Recordings", detail: "Your voice, saved with the text in History", symbol: "recordingtape",
                               color: SettingsTint.red,
                               isOn: Binding(get: { recordings != .off },
                                             set: { $0 ? choose(RecordingScope(rawValue: lastScope) ?? .app, fromToggle: true) : set(.off) }))
                    .confirmationDialog(askTitle, isPresented: $askFromToggle, titleVisibility: .visible) {
                        Button("Turn On", action: turnOnHistoryAndRecord)
                        Button("Main Screen Only") { set(.app) }
                    } message: { Text(askMessage) }
            } footer: {
                Text("To record a memo, hold the record button on the main screen.")
            }

            if recordings != .off {
                // where from
                SettingsSection("Record From") {
                    SettingsChoice(title: "Main Screen", selected: recordings == .app) { set(.app) }
                    SettingsDivider(inset: 16)
                    SettingsChoice(title: "Main Screen and Keyboard", detail: "Also when typing in other apps", selected: recordings == .everywhere) {
                        choose(.everywhere, fromToggle: false)
                    }
                    .confirmationDialog(askTitle, isPresented: $askFromChoice, titleVisibility: .visible) {
                        Button("Turn On", action: turnOnHistoryAndRecord)
                    } message: { Text(askMessage) }
                } footer: {
                    if Bridge.recordingNeedsHistory(recordings, history: saveHistory, inputHistory: Bridge.keyboardHistory) {
                        Text("Turn on Input History in Settings › History to keep the keyboard's recordings.")
                    }
                }

            }
        }
    }
}

/// Translation: which two languages, whether translations are read aloud (the voice itself is under Settings › Voice), and Apple's
/// language packs (downloaded or not).
private struct TranslationSettings: View {
    @EnvironmentObject private var service: DictationService
    @State private var speak = Bridge.speakTranslation

    /// the pair in use ("Українська ⇄ Português"), or Off
    private var pairName: String {
        let l = Bridge.pairLangs(service.translatePair)
        return l.count == 2 ? l.map(Bridge.languageName).joined(separator: " ⇄ ") : "Off".localized
    }

    var body: some View {
        SettingsPage("Translation", area: .green,
                     intro: .init(symbol: "translate",
                                  text: "Speak one language, get the other, translated on this iPhone.")) {
            // which two languages: the same chooser as holding Translate on the main screen
            SettingsSection {
                NavigationLink {
                    ScrollView { TranslationLanguages() }
                        .settingsBackground(.green)
                        .navigationTitle("Languages")
                        .navigationBarTitleDisplayMode(.large)
                } label: {
                    SettingsRow(title: "Languages", symbol: "character.bubble.fill") { Text(verbatim: pairName) }
                }
                .buttonStyle(SettingsRowPress())
                SettingsDivider()
                SettingsToggle("Speak Translation", symbol: "speaker.wave.2.fill", color: SettingsTint.grey,
                               isOn: Binding(get: { speak }, set: { speak = $0; Bridge.speakTranslation = $0 }))
            }

            LanguagePacksSection()
        }
    }
}

/// Voice: the one voice that reads everything aloud (translations, web pages, History): the optional natural
/// voice (download, choice, preview, storage) or Apple's.
struct VoiceSettings: View {
    /// what the voices take on disk (measured when the page opens)
    @State private var usage: Int64?
    @State private var holosUsage: Int64?
    @State private var confirmDelete = false
    @State private var confirmHolosDelete = false
    @State private var kokoroUsage: Int64?
    @State private var confirmKokoroDelete = false
    @ObservedObject private var kokoro = KokoroVoice.shared
    @ObservedObject private var natural = NaturalVoice.shared
    @ObservedObject private var holos = HolosVoice.shared
    @ObservedObject private var custom = CustomVoices.shared

    /// A downloaded voice in Storage: its name, its size, its bin.
    /// Asked first (a large download to get back): the question comes from the bin itself (on iOS 26 a dialog is a
    /// popover from the view it hangs on: on the page, it came from the page's top).
    private func storageRow(_ title: String, symbol: String, color: Color, size: Int64?,
                            confirm: Binding<Bool>, question: LocalizedStringKey,
                            delete: @escaping () -> Void) -> some View {
        HStack(spacing: 14) {
            SettingsRowLabel(title: title, symbol: symbol, color: color)
            Spacer(minLength: Space.s)
            Text(bytes(size)).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            Button("Delete", systemImage: "trash", role: .destructive) { confirm.wrappedValue = true }
                .labelStyle(.iconOnly)
                .foregroundStyle(SettingsTint.red)
                .buttonStyle(.borderless)
                .padding(.leading, 4)
                .confirmationDialog(question, isPresented: confirm, titleVisibility: .visible) {
                    Button("Delete", role: .destructive, action: delete)
                } message: {
                    Text("You can download it again at any time.")
                }
        }
        .settingsRow()
    }

    var body: some View {
        SettingsPage("Voice", area: .violet,
                     intro: .init(symbol: "person.wave.2.fill",
                                  text: "The voice that reads translations, web pages and History aloud.")) {
            SettingsSection("Natural Voice") {
                switch natural.status {
                case .notInstalled, .failed:
                    // as the Ukrainian voice's row: Download Voice, its size on the button
                    Button { natural.download() } label: {
                        SettingsRow(title: "Download Voice", detail: "For English and other languages", symbol: "person.wave.2.fill", color: SettingsTint.violet,
                                    chevron: false) {
                            Text(natural.status == .notInstalled ? "Get · \(NaturalVoice.downloadMB) MB" : "Try Again")
                                .foregroundStyle(Color.brand)
                        }
                    }
                    .buttonStyle(SettingsRowPress())
                    if case .failed(let why) = natural.status {
                        Text(why).font(.footnote).foregroundStyle(Color.live).settingsRow()
                    }
                case .downloading(let p):
                    SettingsProgressRow(title: "Downloading Natural Voice…", progress: p,
                                        note: String(format: "%lld%% of %lld MB · keep Hovir open".localized, Int(p * 100), NaturalVoice.downloadMB))
                case .installed:
                    SettingsToggle("Natural Voice", detail: "Reads pages, History and translations", symbol: "person.wave.2.fill", color: SettingsTint.violet,
                                   isOn: $natural.enabled)
                    if natural.enabled {
                        SettingsDivider()
                        SettingsPicker("Voice", symbol: "person.fill", color: SettingsTint.grey, selection: $natural.voice) {
                            ForEach(NaturalVoice.voices, id: \.id) { Text($0.name).tag($0.id) }
                        }
                        .id(custom.list)  // a voice added or removed: the picker's list again
                        SettingsDivider()
                        Button {
                            Speaker.shared.speak("Привіт! Я перекладаю те, що ви кажете.", lang: "uk")
                        } label: {
                            SettingsRow(title: "Preview", symbol: "play.fill", color: SettingsTint.grey, chevron: false) {
                                switch natural.engine {
                                case .loading(let p):
                                    HStack(spacing: Space.s) {
                                        ProgressView().controlSize(.small)
                                        Text("Loading · \(Int(p * 100))%")
                                    }
                                    .font(.footnote)
                                case .failed:
                                    Text("Apple voice").font(.footnote)
                                default: EmptyView()
                                }
                            }
                        }
                        .buttonStyle(SettingsRowPress())
                        if case .failed(let why) = natural.engine {
                            Text("Natural voice couldn't start: \(why)")
                                .font(.footnote).foregroundStyle(Color.live).settingsRow()
                        }
                    }
                }
            }

            if natural.status == .installed { CustomVoicesSection() }

            EnhancedVoicesSection()

            // what the voices take, each with its bin: apart from the settings above
            if natural.status == .installed || holos.status == .installed || kokoro.status == .installed {
                SettingsSection("Storage") {
                    if natural.status == .installed {
                        storageRow("Natural Voice", symbol: "person.wave.2.fill", color: SettingsTint.grey,
                                   size: usage,
                                   confirm: $confirmDelete, question: "Delete Natural Voice?") { natural.delete() }
                            .task { usage = await Task.detached { NaturalVoice.diskUsage() }.value }
                    }
                    if natural.status == .installed && holos.status == .installed { SettingsDivider() }
                    if holos.status == .installed {
                        storageRow("Enhanced Ukrainian Voice", symbol: "waveform.badge.mic", color: SettingsTint.grey,
                                   size: holosUsage,
                                   confirm: $confirmHolosDelete, question: "Delete Enhanced Ukrainian Voice?") { holos.delete() }
                            .task { holosUsage = await Task.detached { HolosVoice.diskUsage() }.value }
                    }
                    if kokoro.status == .installed {
                        if natural.status == .installed || holos.status == .installed { SettingsDivider() }
                        storageRow("Enhanced English Voice", symbol: "waveform.badge.mic", color: SettingsTint.grey,
                                   size: kokoroUsage,
                                   confirm: $confirmKokoroDelete, question: "Delete Enhanced English Voice?") { kokoro.delete() }
                            .task { kokoroUsage = await Task.detached { KokoroVoice.diskUsage() }.value }
                    }
                }
            }
        }
        .onAppear { natural.preload() }
    }
}

/// Settings › Voice › Your Voices: Supertonic voice styles the user adds from Files (a .json each: a new speaker
/// for the Natural Voice), checked, named, listed with the model's own in every voice picker; each with its bin.
private struct CustomVoicesSection: View {
    @ObservedObject private var custom = CustomVoices.shared
    @ObservedObject private var natural = NaturalVoice.shared
    @State private var importing = false
    @State private var picked: URL?
    @State private var name = ""
    @State private var problem: String?
    /// a voice whose bin was tapped, waiting for the confirmation
    @State private var pendingDelete: CustomVoices.Voice?

    var body: some View {
        SettingsSection("Your Voices") {
            ForEach(custom.list) { v in
                HStack(spacing: Space.s) {
                    Button {
                        natural.voice = v.id
                        Speaker.shared.speak("Hello! This is how I sound.", lang: "en")
                    } label: {
                        HStack {
                            SettingsRowLabel(title: v.name, symbol: "person.fill", color: SettingsTint.grey)
                            Spacer()
                            if natural.voice == v.id {
                                Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Color.brand)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = v }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(SettingsTint.red)
                        .buttonStyle(.borderless)
                        // from the bin (on iOS 26 the dialog is a popover from the view it hangs on)
                        .confirmationDialog("Delete this voice?",
                                            isPresented: Binding(get: { pendingDelete?.id == v.id }, set: { if !$0 { pendingDelete = nil } }),
                                            titleVisibility: .visible) {
                            Button("Delete", role: .destructive) { withAnimation { custom.remove(v) } }
                        } message: {
                            Text("You can add it again from Files.")
                        }
                }
                .settingsRow()
                SettingsDivider()
            }
            SettingsAction("Add Voice…", detail: "A Supertonic voice file (.json)", symbol: "plus",
                           color: SettingsTint.grey) { importing = true }
        } footer: {
            Text("Pick one from Files, and the Natural Voice reads in it.")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result {
                picked = url
                name = url.deletingPathExtension().lastPathComponent
            }
        }
        .alert("Name This Voice", isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } })) {
            TextField("Name", text: $name)
            Button("Add") {
                guard let url = picked else { return }
                do { try custom.add(url, name: name) } catch { problem = error.localizedDescription }
                picked = nil
            }
            Button("Cancel", role: .cancel) { picked = nil }
        }
        .alert("Can't Add This Voice", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) { problem = nil }
        } message: {
            Text(problem ?? "")
        }
        .onAppear { custom.reload() }
    }
}

/// Settings › Voice › Enhanced Voices (beta): voices made for one language each, downloaded on request; a row per
/// language. Ukrainian: HolosTTS. Not installed, its row tells what it is and what it costs; installed, it's a switch
/// with its voice and a preview.
/// Settings › Voice › Enhanced Voices: a voice made for one language, a row each (downloaded on request).
private struct EnhancedVoicesSection: View {
    var body: some View {
        SettingsSection("Enhanced Voices", beta: true) {
            UkrainianVoiceRows()
            SettingsDivider()
            EnglishVoiceRows()
        }
    }
}

/// English: Kokoro (KokoroVoice).
private struct EnglishVoiceRows: View {
    @ObservedObject private var kokoro = KokoroVoice.shared

    private static let icon = "waveform.badge.mic"

    var body: some View {
        switch kokoro.status {
        case .notInstalled, .failed:
            Button { kokoro.download() } label: {
                SettingsRow(title: "English", detail: "Kokoro, clear and natural", symbol: Self.icon, color: SettingsTint.amber, chevron: false) {
                    Text(kokoro.status == .notInstalled ? "Get · \(KokoroVoice.downloadMB) MB" : "Try Again")
                        .foregroundStyle(Color.brand)
                }
            }
            .buttonStyle(SettingsRowPress())
            if case .failed(let why) = kokoro.status {
                Text(why).font(.footnote).foregroundStyle(Color.live).settingsRow()
            }
        case .downloading(let p):
            SettingsProgressRow(title: "Downloading Enhanced English Voice…", progress: p,
                                note: String(format: "%lld%% of %lld MB · keep Hovir open".localized, Int(p * 100), KokoroVoice.downloadMB))
        case .installed:
            SettingsToggle("English", detail: "Kokoro, clear and natural", symbol: Self.icon, color: SettingsTint.amber, isOn: $kokoro.enabled)
                .onChange(of: kokoro.enabled) { _, on in if !on { NaturalVoice.shared.dropKokoro() } }
            if kokoro.enabled {
                SettingsDivider()
                SettingsPicker("Voice", symbol: "person.fill", color: SettingsTint.grey, selection: $kokoro.voice) {
                    ForEach(KokoroVoice.voices, id: \.id) { Text($0.name).tag($0.id) }
                }
                SettingsDivider()
                Button {
                    Speaker.shared.speak("Hi! This is the new English voice. The meeting moved to three o'clock.", lang: "en")
                } label: {
                    SettingsRow(title: "Preview", symbol: "play.fill", color: SettingsTint.grey, chevron: false) {
                        if kokoro.loading {
                            HStack(spacing: Space.s) {
                                ProgressView().controlSize(.small)
                                Text("Loading…")
                            }
                            .font(.footnote)
                        }
                    }
                }
                .buttonStyle(SettingsRowPress())
            }
        }
    }
}

/// Ukrainian: HolosTTS (HolosVoice).
private struct UkrainianVoiceRows: View {
    @ObservedObject private var holos = HolosVoice.shared
    @State private var pronunciationCount = Pronunciations.list.count

    private static let icon = "waveform.badge.mic"

    var body: some View {
        Group {
            switch holos.status {
            case .notInstalled, .failed:
                Button { holos.download() } label: {
                    SettingsRow(title: "Ukrainian", detail: "A voice made for it", symbol: Self.icon, color: SettingsTint.amber, chevron: false) {
                        Text(holos.status == .notInstalled ? "Get · \(HolosVoice.downloadMB) MB" : "Try Again")
                            .foregroundStyle(Color.brand)
                    }
                }
                .buttonStyle(SettingsRowPress())
                if case .failed(let why) = holos.status {
                    Text(why).font(.footnote).foregroundStyle(Color.live).settingsRow()
                }
            case .downloading(let p):
                SettingsProgressRow(title: "Downloading Enhanced Ukrainian Voice…", progress: p,
                                    note: String(format: "%lld%% of %lld MB · keep Hovir open".localized, Int(p * 100), HolosVoice.downloadMB))
            case .installed:
                SettingsToggle("Ukrainian", detail: "A voice made for it", symbol: Self.icon, color: SettingsTint.amber, isOn: $holos.enabled)
                    .onChange(of: holos.enabled) { _, on in if !on { NaturalVoice.shared.dropHolos() } }
                if holos.enabled {
                    SettingsDivider()
                    SettingsPicker("Voice", symbol: "person.fill", color: SettingsTint.grey, selection: $holos.voice) {
                        ForEach(HolosVoice.voices, id: \.id) { Text($0.name).tag($0.id) }
                    }
                    SettingsDivider()
                    Button {
                        Speaker.shared.speak("Привіт! Це новий український голос. Зустріч перенесли на третю годину.", lang: "uk")
                    } label: {
                        SettingsRow(title: "Preview", symbol: "play.fill", color: SettingsTint.grey, chevron: false) {
                            if holos.loading {
                                HStack(spacing: Space.s) {
                                    ProgressView().controlSize(.small)
                                    Text("Loading…")
                                }
                                .font(.footnote)
                            }
                        }
                    }
                    .buttonStyle(SettingsRowPress())
                    SettingsDivider()
                    NavigationLink { PronunciationView() } label: {
                        SettingsRow(title: "Pronunciation", detail: "Your fixes for misread words", symbol: "character.bubble.fill",
                                    color: SettingsTint.grey) {
                            Text(pronunciationCount == 0 ? "" : "\(pronunciationCount)")
                        }
                    }
                    .buttonStyle(SettingsRowPress())
                }
            }
        }
        .onAppear { pronunciationCount = Pronunciations.list.count }
    }
}

/// Keyboard: its layout and how the keys look, sound and feel.
private struct KeyboardSettings: View {
    @State private var layout = Bridge.keyboardLayout
    @State private var autocorrect = Bridge.keyboardAutocorrect
    @State private var predictions = Bridge.keyboardPredictions
    @State private var forgotten = false
    @State private var confirmForget = false
    @State private var keyHaptics = Bridge.keyboardHaptics
    @State private var micGrey = Bridge.keyboardMicGrey
    @State private var mic = Bridge.keyboardMic
    @State private var stayReady = Bridge.keyboardStayReady
    /// each keyboard's language, or Multilang
    @State private var primary = Bridge.keyboardLanguage(slot: "primary")
    @State private var secondary = Bridge.keyboardLanguage(slot: "secondary")

    /// a keyboard set to Multilang: only then is there a list of languages to choose
    private var multilang: Bool { primary == Bridge.multiSlot || secondary == Bridge.multiSlot }

    var body: some View {
        SettingsPage("Keyboard", area: .amber,
                     intro: .init(symbol: "keyboard.fill",
                                  text: "Hovir's keyboard, for dictating in any app: its look and its languages.")) {
            SettingsSection {
                SettingsPicker("Layout", symbol: "keyboard.badge.ellipsis", color: SettingsTint.amber,
                               selection: Binding(get: { layout }, set: { layout = $0; Bridge.keyboardLayout = $0 })) {
                    ForEach(KeyboardLayout.allCases, id: \.self) { Text($0.name).tag($0) }
                }
            }

            // how the keyboard's mic starts (KeyboardMic): every choice shown with what it costs, one tap to pick;
            // Through App: how long the app's session stays for the keyboard, and what iOS shows meanwhile
            SettingsSection("Recording Mode") {
                ForEach(KeyboardMic.allCases, id: \.self) { mode in
                    if mode != KeyboardMic.allCases.first { SettingsDivider() }
                    SettingsChoice(title: mode.name, symbol: mode.symbol, color: SettingsTint.amber,
                                   speed: mode.speed, drawback: mode.drawback, selected: mic == mode) {
                        withAnimation(.smooth(duration: 0.25)) { mic = mode }
                        Bridge.keyboardMic = mode
                        DictationService.shared.holdForKeyboard()
                    }
                }
                if mic == .withMusic {
                    // Through App's own setting: how long the app's session stays after the app is left
                    SettingsSegments(title: "Stay ready after leaving Hovir", values: KeyboardSession.durations,
                                     selection: Binding(get: { stayReady }, set: {
                                         stayReady = $0
                                         Bridge.keyboardStayReady = $0
                                         DictationService.shared.holdForKeyboard()
                                     })) { m in
                        Duration.seconds(m * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
                    }
                    .transition(.opacity)
                }
            }

            // the two keyboards iOS lists for Hovir, each a language chosen here or Multilang; add whichever you
            // like in iOS Settings › Keyboards and switch with the globe
            SettingsSection("Language per Keyboard") {
                SlotKeyboardRow(name: "Hovir Primary", slot: "primary", lang: $primary)
                SettingsDivider()
                SlotKeyboardRow(name: "Hovir Secondary", slot: "secondary", lang: $secondary)
            } footer: {
                Text("Add them in iOS Settings › General › Keyboard.")
            }

            // Multilang's languages, right under the choice that needs them, and only while a keyboard is Multilang
            // (the full keyboard: its space bar switches between them)
            if layout == .full && multilang {
                KeyboardLanguagesSection()
                    .transition(.opacity)
            }

            if layout == .full {

                SettingsSection {
                    SettingsPicker("Mic Key Color", symbol: "paintpalette.fill", color: SettingsTint.grey,
                                   selection: Binding(get: { micGrey }, set: { micGrey = $0; Bridge.keyboardMicGrey = $0 })) {
                        // the key's own colours (Keyboard's Color.mic, .micGreyTint)
                        SettingsColorOption(title: "Blue", color: .systemBlue).tag(false)
                        SettingsColorOption(title: "Grey", color: .systemGray).tag(true)
                    }
                    SettingsDivider()
                    SettingsToggle("Key Haptics", symbol: "hand.tap.fill", color: SettingsTint.grey,
                                   isOn: Binding(get: { keyHaptics }, set: { keyHaptics = $0; Bridge.keyboardHaptics = $0 }))
                    SettingsDivider()
                    SettingsToggle("Autocorrect", symbol: "textformat.abc", color: SettingsTint.grey,
                                   isOn: Binding(get: { autocorrect }, set: { autocorrect = $0; Bridge.keyboardAutocorrect = $0 }))
                    SettingsDivider()
                    // next-word suggestions in the strip when no word is being typed (NextWord)
                    SettingsToggle("Predictive Text", detail: "Suggests the next word", symbol: "text.word.spacing", color: SettingsTint.grey,
                                   isOn: Binding(get: { predictions }, set: { predictions = $0; Bridge.keyboardPredictions = $0 }))
                }
                // apart from the switches: an action, red, asked first
                if predictions {
                    SettingsCard {
                        SettingsAction(forgotten ? "Learned Words Forgotten" : "Forget Learned Words",
                                       symbol: "eraser.fill", destructive: true) {
                            confirmForget = true
                        }
                        .disabled(forgotten)
                        .opacity(forgotten ? 0.5 : 1)
                    }
                    .confirmationDialog("Forget learned words?", isPresented: $confirmForget, titleVisibility: .visible) {
                        Button("Forget", role: .destructive) {
                            NextWordMemory(url: Bridge.nextWordMemoryURL).clear()
                            forgotten = true
                        }
                    } message: {
                        Text("The keyboard forgets the words it learned from your typing. Its built-in suggestions stay.")
                    }
                }
            }
        }
    }
}

/// Settings › Keyboard › Multilang Languages: which languages a keyboard set to Multilang switches between (a swipe of the space bar),
/// from Ukrainian, English and the downloaded ones. At least one stays on; a language still to download links
/// to Dictation's More Languages.
private struct KeyboardLanguagesSection: View {
    @ObservedObject private var store = SpeechModelStore.shared
    @State private var chosen: Set<String> = Bridge.keyboardLanguages ?? Set(Bridge.typingLanguages)
    @State private var showAll = false
    /// the languages on when the page opened: listed first (so they're among the three shown), and kept in that
    /// order while ticking, so rows don't jump
    @State private var onAtOpen: Set<String> = Bridge.keyboardLanguages ?? Set(Bridge.typingLanguages)

    private var available: [String] {
        _ = store.status  // downloaded or deleted meanwhile: the list follows
        let all = Bridge.offeredLanguages.map(\.code).filter { !$0.isEmpty }
        return all.filter(onAtOpen.contains) + all.filter { !onAtOpen.contains($0) }
    }

    var body: some View {
        let on = available.filter(chosen.contains)
        let shown = showAll ? available : Array(available.prefix(3))
        SettingsSection("Multilang Languages") {
            // three (the ones on first), the rest behind Show More
            ForEach(shown, id: \.self) { code in
                if code != shown.first { SettingsDivider(inset: 16) }
                Toggle(isOn: Binding(get: { chosen.contains(code) }, set: { set(code, $0) })) {
                    HStack(spacing: 12) {
                        SettingsBadge(text: Bridge.shortName(code))
                        Text(verbatim: Bridge.languageName(code))
                    }
                }
                .tint(Color.brand)
                // the last one left can't go: the keyboard needs a language
                .disabled(on == [code])
                .settingsRow()
            }
            if available.count > 3 {
                SettingsDivider(inset: 16)
                SettingsShowMore(showAll: $showAll)
            }
        } footer: {
            Text("Swipe the space bar to switch.")
        }
        .onAppear { store.refresh() }
    }

    private func set(_ code: String, _ on: Bool) {
        // never chosen yet: start from the default (English and the iPhone's language)
        if Bridge.keyboardLanguages == nil { chosen = Set(Bridge.typingLanguages) }
        if on { chosen.insert(code) } else { chosen.remove(code) }
        Bridge.keyboardLanguages = chosen
    }
}

/// History: what's kept, and clearing it.
private struct HistorySettings: View {
    @EnvironmentObject private var history: HistoryStore
    @AppStorage("saveHistory") private var saveHistory = true
    @State private var keyboardHistory = Bridge.keyboardHistory
    /// Input History turned off while the keyboard keeps recordings: asked first (they stop too)
    @State private var confirmInputOff = false
    @State private var confirmClear = false
    @State private var confirmFirst = false

    var body: some View {
        SettingsPage("History", area: .teal,
                     intro: .init(symbol: "clock.arrow.trianglehead.counterclockwise.rotate.90",
                                  text: "Everything you dictate, kept only on this iPhone.")) {
            SettingsSection {
                SettingsToggle("Keep History", symbol: "clock.arrow.trianglehead.counterclockwise.rotate.90",
                               color: SettingsTint.teal, isOn: $saveHistory)
                if saveHistory {
                    SettingsDivider()
                    SettingsToggle("Input History", detail: "What you dictate in other apps", symbol: "keyboard.fill",
                                   color: SettingsTint.grey,
                                   isOn: Binding(get: { keyboardHistory }, set: { on in
                                       if !on && Bridge.recordings == .everywhere { confirmInputOff = true; return }
                                       keyboardHistory = on; Bridge.keyboardHistory = on
                                   }))
                    .confirmationDialog("Turn Off Input History?", isPresented: $confirmInputOff, titleVisibility: .visible) {
                        Button("Turn Off", role: .destructive) {
                            keyboardHistory = false
                            Bridge.keyboardHistory = false
                            // the keyboard's recordings stop with it; the main screen's go on
                            Bridge.recordings = Bridge.recordingsWithoutInputHistory(Bridge.recordings)
                            UserDefaults.standard.set(RecordingScope.app.rawValue, forKey: "lastRecordingScope")
                        }
                    } message: {
                        Text("Recording from the keyboard stops too. The main screen keeps its recordings.")
                    }
                }
            } footer: {
                if !saveHistory { Text("Nothing you dictate is saved.") }
            }

            if !history.items.isEmpty {
                SettingsSection {
                    // asked twice: a question on the button, then a warning that nothing comes back
                    SettingsAction("Clear History", destructive: true) { confirmFirst = true }
                        .confirmationDialog("Delete all dictations?", isPresented: $confirmFirst, titleVisibility: .visible) {
                            Button("Delete All", role: .destructive) { confirmClear = true }
                        }
                        .alert("Clear History", isPresented: $confirmClear) {
                            Button("Clear History", role: .destructive) { history.clear() }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("Every dictation, conversation, article and recording is deleted from this iPhone. This can't be undone: they can't be restored.")
                        }
                }
            }
        }
    }
}

/// Licences and credits for everything Hovir ships with (required by the licences themselves).
struct AcknowledgementsView: View {
    private struct Credit: Identifiable {
        let id = UUID()
        let name: String, license: String, note: String, url: String
    }

    private let credits = [
        Credit(name: "Hovir", license: "GPL-3.0-or-later",
               note: "This app's source code. Free software: you may study, change and share it.",
               url: "https://github.com/everythings-gonna-be-alright/hovir"),
        Credit(name: "tinyasr", license: "GPL-3.0-or-later",
               note: "Speech recognition library and models (more languages downloaded on request), and tinylid, its spoken language identification. By dkaraush.",
               url: "https://github.com/dkaraush/tinyasr"),
        Credit(name: "YODAS v3", license: "CC BY 3.0",
               note: "Speech data the recognition models were trained on (ESPnet).",
               url: "https://huggingface.co/datasets/espnet/yodas3"),
        Credit(name: "Tatoeba", license: "CC BY 2.0 FR",
               note: "Everyday sentences the keyboard's next-word suggestions were built from.",
               url: "https://tatoeba.org"),
        Credit(name: "Silero VAD", license: "MIT", note: "Voice activity detection.",
               url: "https://github.com/snakers4/silero-vad"),
        Credit(name: "Supertonic 3", license: "OpenRAIL-M (model) · MIT (code)",
               note: "Natural voice, by Supertone. Downloaded on request; use is subject to its licence's restrictions.",
               url: "https://huggingface.co/Supertone/supertonic-3"),
        Credit(name: "HolosTTS", license: "MIT", note: "Ukrainian voice (beta), by patriotyk. Downloaded on request.",
               url: "https://huggingface.co/patriotyk/HolosTTS"),
        Credit(name: "Kokoro-82M", license: "Apache-2.0", note: "English voice (beta) and its voices, by hexgrad. Downloaded on request.",
               url: "https://huggingface.co/hexgrad/Kokoro-82M"),
        Credit(name: "misaki", license: "Apache-2.0", note: "English pronunciation for that voice: dictionaries and a model for new words, by hexgrad and PeterReid; ported to Swift as MisakiSwift by mlalma.",
               url: "https://github.com/hexgrad/misaki"),
        Credit(name: "ukrainian-word-stress", license: "MIT", note: "Ukrainian stress dictionary, by patriotyk / lang-uk; words from «Словники України» (УМІФ НАН України).",
               url: "https://github.com/patriotyk/ukrainian-word-stress"),
        Credit(name: "ipa-uk", license: "MIT", note: "Ukrainian pronunciation rules (after Wiktionary's Module:uk-pronunciation).",
               url: "https://github.com/patriotyk/ipa-uk"),
        Credit(name: "tinyAccent", license: "Apache-2.0 (code) · CC BY-SA 4.0 (model)",
               note: "Ukrainian word stress, read in context, for both Ukrainian voices, by 314rock. Its model learned from Ukrainian Wiktionary and Wikipedia.",
               url: "https://github.com/314rock/TinyAccentor"),
        Credit(name: "marisa-trie", license: "BSD-2-Clause", note: "Reads the stress dictionary, by Susumu Yata.",
               url: "https://github.com/s-yata/marisa-trie"),
        Credit(name: "ONNX Runtime", license: "MIT", note: "Runs the natural voice model, by Microsoft.",
               url: "https://github.com/microsoft/onnxruntime"),
    ]

    var body: some View {
        SettingsPage("Acknowledgements") {
            SettingsCard {
                ForEach(credits) { c in
                    if c.id != credits.first?.id { SettingsDivider(inset: 16) }
                    VStack(alignment: .leading, spacing: Space.xs) {
                        HStack {
                            Text(c.name).font(.headline)
                            Spacer()
                            Text(c.license).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        Text(c.note.localized).font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let url = URL(string: c.url) {
                            Link(c.url.replacingOccurrences(of: "https://", with: ""), destination: url)
                                .font(.footnote)
                        }
                    }
                    .settingsRow()
                }
            }
        }
    }
}

/// Hovir Primary / Secondary in Settings › Keyboard › Language per Keyboard: its iOS name, the language it types in
/// as a tag in front (the globe: Multilang) and to pick (Ukrainian, English and the downloaded ones, or Multilang).
private struct SlotKeyboardRow: View {
    let name: String
    let slot: String
    @Binding var lang: String

    private var multi: Bool { lang == Bridge.multiSlot }

    var body: some View {
        SettingsPicker(name, detail: multi ? "Several languages" : "One language",
                       symbol: "globe", badge: multi || lang.isEmpty ? "" : Bridge.shortName(lang),
                       selection: Binding(get: { lang }, set: { v in
                           withAnimation(.smooth(duration: 0.25)) { lang = v }
                           Bridge.setKeyboardLanguage(v, slot: slot)
                       })) {
            ForEach(Bridge.typingLanguagesAll, id: \.self) { Text(verbatim: Bridge.languageName($0)).tag($0) }
            // or Multilang: the languages listed under this section, swiped on the space bar
            Text("Multilang").tag(Bridge.multiSlot)
        }
    }
}
