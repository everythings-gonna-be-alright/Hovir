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
    #endif

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Space.l) {
                    SettingsSection("Speak") {
                        link(DictationSettings(), "Dictation", detail: "Language, proofreading, words it fixes",
                             symbol: "waveform.and.mic", color: SettingsTint.blue,
                             value: (languageOptions.first { $0.code == service.langs }?.name ?? "Automatic").localized)
                        SettingsDivider()
                        // voice memos: recording one, and keeping dictations' recordings (from where)
                        link(VoiceMemoSettings(), "Recordings", detail: "Voice memos, and your voice kept with the text",
                             symbol: "recordingtape", color: SettingsTint.red, value: recordingsOn ? "On".localized : "Off".localized)
                    }

                    SettingsSection("Translate & Listen") {
                        link(TranslationSettings(), "Translation", detail: "Languages, and reading translations aloud",
                             symbol: "translate", color: SettingsTint.green,
                             value: Bridge.speakTranslation ? "Read Aloud".localized : "Text Only".localized)
                        SettingsDivider()
                        // the voice reads translations, web pages and History: its own page, not under Translation
                        link(VoiceSettings(), "Voice", detail: "Who reads translations, pages and History to you",
                             symbol: "person.wave.2.fill", color: SettingsTint.violet,
                             value: natural.status == .installed && natural.enabled
                                ? (NaturalVoice.voices.first { $0.id == natural.voice }?.name ?? "Natural voice".localized)
                                : "Apple voice".localized)
                    }

                    SettingsSection("Keyboard & History") {
                        link(KeyboardSettings(), "Keyboard", detail: "Its languages, look and learned words",
                             symbol: "keyboard.fill", color: SettingsTint.amber, value: Bridge.keyboardLayout.name)
                        SettingsDivider()
                        link(HistorySettings(), "History", detail: "What's kept on this iPhone",
                             symbol: "clock.arrow.trianglehead.counterclockwise.rotate.90", color: SettingsTint.grey,
                             value: saveHistory ? "On".localized : "Off".localized)
                    }

                    TipJarSection(card: true)

                    SettingsSection("About") {
                        // is Hovir set up: one row (ready, or what's left with the next step's button)
                        SetupStatusRow(keyboardReady: keyboardReady)
                        SettingsDivider()
                        // the welcome tour again, from its first page
                        SettingsAction("Welcome Tour", symbol: "hand.wave.fill") {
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
            // HOVIR_SETTINGS=about: opened at the bottom (About, the setup row)
            .defaultScrollAnchor(ProcessInfo.processInfo.environment["HOVIR_SETTINGS"] == "about" ? .bottom : nil)
            #endif
            .readableColumn()
            .background(Color.page.ignoresSafeArea())
            // the page's title says whose settings these are (App Review 5.2.5); the tab stays "Settings"
            .navigationTitle("Hovir Settings")
            #if DEBUG
            // HOVIR_SETTINGS=translation|keyboard|voice|dictation|history|memos: open that page (simulator screenshots; with HOVIR_TAB=settings)
            .navigationDestination(isPresented: $debugTranslation) { TranslationSettings() }
            .navigationDestination(isPresented: $debugKeyboard) { KeyboardSettings() }
            .navigationDestination(isPresented: $debugVoice) { VoiceSettings() }
            .navigationDestination(isPresented: $debugDictation) { DictationSettings() }
            .navigationDestination(isPresented: $debugHistory) { HistorySettings() }
            .navigationDestination(isPresented: $debugMemos) { VoiceMemoSettings() }
            .onAppear {
                switch ProcessInfo.processInfo.environment["HOVIR_SETTINGS"] {
                case "translation": debugTranslation = true
                case "keyboard": debugKeyboard = true
                case "voice": debugVoice = true
                case "dictation": debugDictation = true
                case "history": debugHistory = true
                case "memos": debugMemos = true
                default: break
                }
            }
            #endif
            .onAppear { keyboardReady = Bridge.keyboardReady; recordingsOn = Bridge.recordings != .off; natural.preload() }
            .onChange(of: scenePhase) { if scenePhase == .active { keyboardReady = Bridge.keyboardReady } }
        }
    }

    /// A row opening its page.
    private func link<D: View>(_ destination: D, _ title: String, detail: String, symbol: String, color: Color,
                               value: String) -> some View {
        NavigationLink { destination } label: {
            SettingsRow(title: title, detail: detail, symbol: symbol, color: color) { Text(value) }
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
        SettingsPage("Dictation") {
            // what's heard: the language
            SettingsSection {
                SettingsPicker("Language", symbol: "globe", selection: $service.langs) {
                    ForEach(languageOptions, id: \.code) { Text($0.name.localized).tag($0.code) }
                }
            } footer: {
                Text("Automatic recognizes Ukrainian and English. Choosing one is a little more accurate.")
            }
            // more languages to download, right here (each group its own card)
            SpeechLanguagesSection(showsHeader: true)

            // what's done with it: fixed by Apple Intelligence
            SettingsSection {
                SettingsToggle("Fix Mistakes", symbol: "wand.and.sparkles", color: SettingsTint.violet, beta: true,
                               isOn: $proofreader.enabled)
            } footer: {
                if proofreader.enabled, let why = proofreader.unavailableReason {
                    Text(why).foregroundStyle(Color.live)
                } else {
                    Text("Apple's on-device language model fixes misheard words, spelling and punctuation in each finished phrase. It may sometimes change what you said. Nothing leaves your iPhone.")
                }
            }

            // when it stops, and what happens to the text then: each with its own line under it
            SettingsSection {
                SettingsPicker("Stop After Silence", symbol: "timer", color: SettingsTint.amber, selection: $stopAfterSilence) {
                    Text("Off").tag(0.0)
                    ForEach([3.0, 5.0, 10.0], id: \.self) { t in
                        Text(Duration.seconds(t).formatted(.units(allowed: [.seconds], width: .abbreviated))).tag(t)
                    }
                }
            } footer: {
                Text("Ends recording by itself after that long without speech.")
            }
            SettingsSection {
                SettingsToggle("Copy When Finished", symbol: "doc.on.clipboard.fill", isOn: $copyWhenFinished)
            } footer: {
                Text("Puts the text on the clipboard when you stop, ready to paste.")
            }
            SettingsSection {
                NavigationLink { WordReplacementsView() } label: {
                    SettingsRow(title: "Word Replacements", symbol: "arrow.trianglehead.swap", color: SettingsTint.green) {
                        Text(replacementCount == 0 ? "" : "\(replacementCount)")
                    }
                }
                .buttonStyle(SettingsRowPress())
            } footer: {
                Text("Fixes words it often gets wrong, in the app and the keyboard.")
            }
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
        SettingsPage("Word Replacements") {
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

    private func set(_ scope: RecordingScope) {
        withAnimation(.smooth) { recordings = scope }
        Bridge.recordings = scope
        if scope != .off { lastScope = scope.rawValue }
    }

    var body: some View {
        SettingsPage("Recordings") {
            // the one switch: everything else only matters when it's on
            SettingsSection {
                SettingsToggle("Keep Recordings", symbol: "recordingtape", color: SettingsTint.red,
                               isOn: Binding(get: { recordings != .off },
                                             set: { set($0 ? RecordingScope(rawValue: lastScope) ?? .app : .off) }))
            } footer: {
                Text("Your voice is kept with the text in History, as a voice memo. Listen plays it. It stays on this iPhone.")
            }

            if recordings != .off {
                // where from
                SettingsSection("Record From") {
                    SettingsChoice(title: "Main Screen", selected: recordings == .app) { set(.app) }
                    SettingsDivider(inset: 16)
                    SettingsChoice(title: "Main Screen and Keyboard", selected: recordings == .everywhere) { set(.everywhere) }
                } footer: {
                    if recordings == .everywhere && !Bridge.keyboardHistory {
                        Text("Turn on Input History in Settings › History to keep the keyboard's recordings.")
                    }
                }

                // how: there's no button here, it's the main screen's, held
                SettingsSection("How to Record") {
                    HStack(alignment: .top, spacing: 14) {
                        SettingsGlyph(symbol: "hand.tap.fill", color: SettingsTint.red)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Hold the Record Button").font(.headline)
                            Text("On the main screen, touch and hold the record button to record a voice memo. Tap it to stop. It's saved in History with its text.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .settingsRow()
                    .accessibilityElement(children: .combine)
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
        SettingsPage("Translation") {
            // which two languages: the same chooser as holding Translate on the main screen
            SettingsSection {
                NavigationLink {
                    ScrollView { TranslationLanguages() }
                        .background(Color.page.ignoresSafeArea())
                        .navigationTitle("Languages")
                        .navigationBarTitleDisplayMode(.inline)
                } label: {
                    SettingsRow(title: "Languages", symbol: "character.bubble.fill") { Text(verbatim: pairName) }
                }
                .buttonStyle(SettingsRowPress())
            } footer: {
                Text("Also: touch and hold Translate on the main screen.")
            }

            SettingsSection {
                SettingsToggle("Speak Translation", symbol: "speaker.wave.2.fill", color: SettingsTint.green,
                               isOn: Binding(get: { speak }, set: { speak = $0; Bridge.speakTranslation = $0 }))
            } footer: {
                Text("Reads each translation aloud when you stop speaking.")
            }

            LanguagePacksSection()
        }
    }
}

/// Voice: the one voice that reads everything aloud (translations, web pages, History): the optional natural
/// voice (download, choice, preview, storage) or Apple's.
struct VoiceSettings: View {
    /// what the natural voice takes on disk (measured when the page opens)
    @State private var usage: Int64?
    @State private var confirmDelete = false
    @ObservedObject private var natural = NaturalVoice.shared
    @ObservedObject private var custom = CustomVoices.shared

    var body: some View {
        SettingsPage("Voice") {
            SettingsSection("Natural Voice") {
                switch natural.status {
                case .notInstalled, .failed:
                    // as the Ukrainian voice's row: Download Voice, its size on the button
                    Button { natural.download() } label: {
                        SettingsRow(title: "Download Voice", symbol: "person.wave.2.fill", color: SettingsTint.violet,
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
                    SettingsToggle("Natural Voice", symbol: "person.wave.2.fill", color: SettingsTint.violet,
                                   isOn: $natural.enabled)
                    if natural.enabled {
                        SettingsDivider()
                        SettingsPicker("Voice", symbol: "person.crop.circle.fill", selection: $natural.voice) {
                            ForEach(NaturalVoice.voices, id: \.id) { Text($0.name).tag($0.id) }
                        }
                        .id(custom.list)  // a voice added or removed: the picker's list again
                        SettingsDivider()
                        Button {
                            Speaker.shared.speak("Привіт! Я перекладаю те, що ви кажете.", lang: "uk")
                        } label: {
                            SettingsRow(title: "Preview", symbol: "play.fill", color: SettingsTint.green, chevron: false) {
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
                    SettingsDivider()
                    SettingsRow(title: "Storage Used", symbol: "internaldrive.fill", color: SettingsTint.grey, chevron: false) {
                        Text(bytes(usage))
                    }
                    .task { usage = await Task.detached { NaturalVoice.diskUsage() }.value }
                    SettingsDivider()
                    // as the Ukrainian voice's: asked first, on the button (a large download to get back)
                    SettingsAction("Delete", destructive: true) { confirmDelete = true }
                        .confirmationDialog("Delete Natural Voice?", isPresented: $confirmDelete, titleVisibility: .visible) {
                            Button("Delete", role: .destructive) { natural.delete() }
                        } message: {
                            Text("You can download it again at any time.")
                        }
                }
            } footer: {
                Text(natural.status == .installed
                     ? "Supertonic 3 by Supertone, running on this iPhone's CPU. The keyboard uses Apple's voices."
                     : "A more natural voice for English and other languages, downloaded once. Runs offline on this iPhone's CPU. Without it, Apple's voices are used. Supertonic 3 by Supertone (OpenRAIL-M).")
            }

            if natural.status == .installed { CustomVoicesSection() }

            UkrainianVoiceSection()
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
                            SettingsRowLabel(title: v.name, symbol: "person.crop.circle.fill", color: SettingsTint.violet)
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
                }
                .settingsRow()
                SettingsDivider()
            }
            SettingsAction("Add Voice…", symbol: "plus", color: SettingsTint.violet) { importing = true }
        } footer: {
            Text("Add a Supertonic voice style (.json) from Files: a new speaker for the Natural Voice. It stays on this iPhone.")
        }
        .confirmationDialog("Delete this voice?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible, presenting: pendingDelete) { v in
            Button("Delete", role: .destructive) { withAnimation { custom.remove(v) } }
        } message: { _ in
            Text("You can add it again from Files.")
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

/// Settings › Voice › Enhanced Ukrainian Voice (beta): HolosTTS, a voice made for Ukrainian, downloaded on request.
/// One row tells what it is and what it costs; installed, it's a switch with its voice, a preview and storage.
private struct UkrainianVoiceSection: View {
    @ObservedObject private var holos = HolosVoice.shared
    @State private var usage: Int64?
    @State private var confirmDelete = false

    private static let icon = "waveform.badge.mic"

    var body: some View {
        SettingsSection("Enhanced Ukrainian Voice", beta: true) {
            switch holos.status {
            case .notInstalled, .failed:
                Button { holos.download() } label: {
                    SettingsRow(title: "Download Voice", symbol: Self.icon, color: SettingsTint.amber, chevron: false) {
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
                SettingsToggle("Ukrainian Voice", symbol: Self.icon, color: SettingsTint.amber, isOn: $holos.enabled)
                    .onChange(of: holos.enabled) { _, on in if !on { NaturalVoice.shared.dropHolos() } }
                if holos.enabled {
                    SettingsDivider()
                    SettingsPicker("Voice", symbol: "person.crop.circle.fill", selection: $holos.voice) {
                        ForEach(HolosVoice.voices, id: \.id) { Text($0.name).tag($0.id) }
                    }
                    SettingsDivider()
                    Button {
                        Speaker.shared.speak("Привіт! Це новий український голос. Зустріч перенесли на третю годину.", lang: "uk")
                    } label: {
                        SettingsRow(title: "Preview", symbol: "play.fill", color: SettingsTint.green, chevron: false) {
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
                }
                SettingsDivider()
                SettingsRow(title: "Storage Used", symbol: "internaldrive.fill", color: SettingsTint.grey, chevron: false) {
                    Text(bytes(usage))
                }
                .task { usage = await Task.detached { HolosVoice.diskUsage() }.value }
                SettingsDivider()
                SettingsAction("Delete", destructive: true) { confirmDelete = true }
                    .confirmationDialog("Delete Enhanced Ukrainian Voice?", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { holos.delete() }
                    } message: {
                        Text("You can download it again at any time.")
                    }
            }
        } footer: {
            Text("A voice made for Ukrainian: clearer stress, names and numbers. Runs offline on this iPhone and keeps reading with the screen locked. Beta: a few words may still be stressed wrong. HolosTTS by patriotyk.")
        }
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

    var body: some View {
        SettingsPage("Keyboard") {
            SettingsSection {
                SettingsPicker("Layout", symbol: "keyboard.badge.ellipsis", color: SettingsTint.amber,
                               selection: Binding(get: { layout }, set: { layout = $0; Bridge.keyboardLayout = $0 })) {
                    ForEach(KeyboardLayout.allCases, id: \.self) { Text($0.name).tag($0) }
                }
            } footer: {
                Text(layout == .full ? "A complete keyboard with a mic key. Swipe the space bar to switch language, hold it to move the cursor."
                                     : "One big button: tap and speak.")
            }

            if layout == .full {
                KeyboardLanguagesSection()

                SettingsSection {
                    SettingsPicker("Mic Key Color", symbol: "paintpalette.fill",
                                   selection: Binding(get: { micGrey }, set: { micGrey = $0; Bridge.keyboardMicGrey = $0 })) {
                        Text("Blue").tag(false)
                        Text("Grey").tag(true)
                    }
                    SettingsDivider()
                    SettingsToggle("Key Haptics", symbol: "hand.tap.fill", color: SettingsTint.amber,
                                   isOn: Binding(get: { keyHaptics }, set: { keyHaptics = $0; Bridge.keyboardHaptics = $0 }))
                    SettingsDivider()
                    SettingsToggle("Autocorrect", symbol: "textformat.abc.dottedunderline", color: SettingsTint.violet,
                                   isOn: Binding(get: { autocorrect }, set: { autocorrect = $0; Bridge.keyboardAutocorrect = $0 }))
                    SettingsDivider()
                    // next-word suggestions in the strip when no word is being typed (NextWord)
                    SettingsToggle("Predictive Text", symbol: "text.word.spacing", color: SettingsTint.green,
                                   isOn: Binding(get: { predictions }, set: { predictions = $0; Bridge.keyboardPredictions = $0 }))
                    if predictions {
                        SettingsDivider()
                        // as every destructive action: red, asked first, with what it means
                        SettingsAction(forgotten ? "Learned Words Forgotten" : "Forget Learned Words",
                                       symbol: "eraser.fill", destructive: true) {
                            confirmForget = true
                        }
                        .disabled(forgotten)
                        .opacity(forgotten ? 0.5 : 1)
                        .confirmationDialog("Forget learned words?", isPresented: $confirmForget, titleVisibility: .visible) {
                            Button("Forget", role: .destructive) {
                                NextWordMemory(url: Bridge.nextWordMemoryURL).clear()
                                forgotten = true
                            }
                        } message: {
                            Text("The keyboard forgets the words it learned from your typing. Its built-in suggestions stay.")
                        }
                    }
                } footer: {
                    Text("The keyboard types what you say, without translating, all on this iPhone.")
                }
            }

            // the two keyboards iOS lists for Hovir, each a language chosen here or Multilang; add whichever you
            // like in iOS Settings › Keyboards and switch with the globe
            SettingsSection("Available Keyboards") {
                SlotKeyboardRow(name: "Hovir Primary", slot: "primary")
                SettingsDivider()
                SlotKeyboardRow(name: "Hovir Secondary", slot: "secondary")
            } footer: {
                // a monochrome globe (the emoji was coloured)
                Text("Pick a language for each. Add keyboards in Settings › General › Keyboard; switch with \(Image(systemName: "globe")).")
            }
        }
    }
}

/// Settings › Keyboard › Languages: which languages a keyboard set to Multilang switches between (a swipe of the space bar),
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
        SettingsSection("Languages") {
            // three (the ones on first), the rest behind Show More
            ForEach(shown, id: \.self) { code in
                if code != shown.first { SettingsDivider(inset: 16) }
                Toggle(isOn: Binding(get: { chosen.contains(code) }, set: { set(code, $0) })) {
                    HStack(spacing: 12) {
                        Text(verbatim: Bridge.shortName(code))
                            .font(.caption.weight(.bold))
                            .monospaced()
                            .frame(width: 34, height: 24)
                            .background(Color.primary.opacity(0.08), in: .capsule)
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
            Text(available.count < Bridge.languages.filter { !$0.code.isEmpty }.count
                 ? "Swipe the space bar to switch between them. More languages: Settings › Dictation › More Languages."
                 : "Swipe the space bar to switch between them.")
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
    @State private var confirmClear = false
    @State private var confirmFirst = false

    var body: some View {
        SettingsPage("History") {
            SettingsSection {
                SettingsToggle("Keep History", symbol: "clock.arrow.trianglehead.counterclockwise.rotate.90",
                               color: SettingsTint.grey, isOn: $saveHistory)
                if saveHistory {
                    SettingsDivider()
                    SettingsToggle("Input History", symbol: "keyboard.fill", color: SettingsTint.amber,
                                   isOn: Binding(get: { keyboardHistory }, set: { keyboardHistory = $0; Bridge.keyboardHistory = $0 }))
                }
            } footer: {
                Text(saveHistory ? "Input History keeps what you dictate with the keyboard in other apps. History stays on this iPhone."
                                 : "Nothing you dictate is saved.")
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
        Credit(name: "ukrainian-word-stress", license: "MIT", note: "Ukrainian stress dictionary, by patriotyk / lang-uk; words from «Словники України» (УМІФ НАН України).",
               url: "https://github.com/patriotyk/ukrainian-word-stress"),
        Credit(name: "ipa-uk", license: "MIT", note: "Ukrainian pronunciation rules (after Wiktionary's Module:uk-pronunciation).",
               url: "https://github.com/patriotyk/ipa-uk"),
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

/// Hovir Primary / Secondary in Settings › Keyboard: its iOS name and the one language it types in, to pick
/// (Ukrainian, English and the downloaded ones), or Multilang.
private struct SlotKeyboardRow: View {
    let name: String
    let slot: String
    @State private var lang = ""

    var body: some View {
        SettingsPicker(name, symbol: "keyboard.fill", color: SettingsTint.amber,
                       selection: Binding(get: { lang }, set: { lang = $0; Bridge.setKeyboardLanguage($0, slot: slot) })) {
            ForEach(Bridge.typingLanguagesAll, id: \.self) { Text(verbatim: Bridge.languageName($0)).tag($0) }
            // or Multilang: the languages above, swiped on the space bar
            Text("Multilang").tag(Bridge.multiSlot)
        }
        .onAppear { lang = Bridge.keyboardLanguage(slot: slot) }
    }
}
