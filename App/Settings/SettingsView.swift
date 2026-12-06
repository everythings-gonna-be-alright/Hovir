import SwiftUI

/// The dictation languages to pick from (shared with the keyboard's): Auto, Ukrainian, English and the downloaded ones.
var languageOptions: [(code: String, short: String, name: String)] { Bridge.offeredLanguages }

/// Settings as iOS lays them out: the keyboard's setup first, then one row per area (each showing its current
/// value and opening its own page), support, and about.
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
            Form {
                Section {
                    NavigationLink { DictationSettings() } label: {
                        LabeledContent {
                            Text((languageOptions.first { $0.code == service.langs }?.name ?? "Automatic").localized)
                        } label: {
                            SettingsLabel("Dictation", symbol: "mic.fill", color: .blue)
                        }
                    }
                    // voice memos: recording one, and keeping dictations' recordings (from where)
                    NavigationLink { VoiceMemoSettings() } label: {
                        LabeledContent {
                            Text(recordingsOn ? "On".localized : "Off".localized)
                        } label: {
                            SettingsLabel("Recordings", symbol: "waveform", color: .red)
                        }
                    }
                    NavigationLink { TranslationSettings() } label: {
                        LabeledContent {
                            Text(Bridge.speakTranslation ? "Read Aloud".localized : "Text Only".localized)
                        } label: {
                            SettingsLabel("Translation", symbol: "translate", color: .green)
                        }
                    }
                    // the voice reads translations, web pages and History: its own page, not under Translation
                    NavigationLink { VoiceSettings() } label: {
                        LabeledContent {
                            Text(natural.status == .installed && natural.enabled
                                 ? (NaturalVoice.voices.first { $0.id == natural.voice }?.name ?? "Natural voice".localized)
                                 : "Apple voice".localized)
                        } label: {
                            SettingsLabel("Voice", symbol: "waveform.and.person.filled", color: .orange)
                        }
                    }
                    NavigationLink { KeyboardSettings() } label: {
                        LabeledContent {
                            Text(Bridge.keyboardLayout.name)
                        } label: {
                            SettingsLabel("Keyboard", symbol: "keyboard.badge.ellipsis", color: .indigo)
                        }
                    }
                    NavigationLink { HistorySettings() } label: {
                        LabeledContent {
                            Text(saveHistory ? "On".localized : "Off".localized)
                        } label: {
                            SettingsLabel("History", symbol: "clock.arrow.circlepath", color: .gray)
                        }
                    }
                }

                TipJarSection()

                Section {
                    // the keyboard's status, here with the app's other facts: Ready, or Set Up (straight to Hovir's
                    // page in iOS Settings, where its Keyboards switches are)
                    if keyboardReady {
                        LabeledContent {
                            Label("Ready", systemImage: "checkmark.circle.fill")
                                .labelStyle(.titleAndIcon)
                                .foregroundStyle(.secondary)
                        } label: {
                            SettingsLabel("Hovir Keyboard", symbol: "keyboard", color: .cyan)
                        }
                    } else {
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        } label: {
                            LabeledContent {
                                Text("Set Up").foregroundStyle(Color.brand)
                            } label: {
                                SettingsLabel("Hovir Keyboard", symbol: "keyboard", color: .cyan)
                            }
                        }
                        .tint(.primary)
                    }
                    // the welcome tour again, from its first page
                    Button {
                        UserDefaults.standard.set(0, forKey: "onboardingStep")
                        onboarded = false
                    } label: {
                        SettingsLabel("Welcome Tour", symbol: "sparkles", color: .brand)
                    }
                    .tint(.primary)
                    NavigationLink {
                        AcknowledgementsView()
                    } label: {
                        SettingsLabel("Acknowledgements", symbol: "doc.text", color: .gray)
                    }
                    Link(destination: URL(string: "https://github.com/everythings-gonna-be-alright/hovir/blob/main/PRIVACY.md")!) {
                        SettingsLabel("Privacy Policy", symbol: "hand.raised.fill", color: .blue)
                    }
                    .tint(.primary)
                    Link(destination: URL(string: "https://github.com/everythings-gonna-be-alright/hovir")!) {
                        SettingsLabel("Source Code", symbol: "chevron.left.forwardslash.chevron.right", color: .black)
                    }
                    .tint(.primary)
                } header: {
                    Text("About")
                } footer: {
                    Text("Hovir \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") · speech recognition by tinyasr · voice by Supertonic")
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                        .padding(.top, Space.s)
                }
            }
                .readableColumn()
            .navigationTitle("Hovir Settings")  // App Review (5.2.5): not to be taken for iOS's Settings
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
        Form {
            // what's heard: the language
            Section {
                Picker(selection: $service.langs) {
                    ForEach(languageOptions, id: \.code) { Text($0.name.localized).tag($0.code) }
                } label: {
                    SettingsLabel("Language", symbol: "globe", color: .blue)
                }
            } footer: {
                Text("Automatic recognizes Ukrainian and English. Choosing one is a little more accurate.")
            }
            // more languages to download, right here (each group its own card)
            SpeechLanguagesSection(showsHeader: true)

            // what's done with it: fixed by Apple Intelligence
            Section {
                Toggle(isOn: $proofreader.enabled) {
                    HStack(spacing: 8) {
                        SettingsLabel("Fix Mistakes", symbol: "text.badge.checkmark", color: .purple)
                        // the same small yellow badge as the Enhanced Ukrainian Voice's
                        Text("Beta")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Color.yellow, in: .capsule)
                    }
                }
            } footer: {
                if proofreader.enabled, let why = proofreader.unavailableReason {
                    Text(why).foregroundStyle(Color.live)
                } else {
                    Text("Apple's on-device language model fixes misheard words, spelling and punctuation in each finished phrase. It may sometimes change what you said. Nothing leaves your iPhone.")
                }
            }

            // when it stops, and what happens to the text then: each with its own line under it
            Section {
                Picker(selection: $stopAfterSilence) {
                    Text("Off").tag(0.0)
                    ForEach([3.0, 5.0, 10.0], id: \.self) { t in
                        Text(Duration.seconds(t).formatted(.units(allowed: [.seconds], width: .abbreviated))).tag(t)
                    }
                } label: {
                    SettingsLabel("Stop After Silence", symbol: "timer", color: .orange)
                }
            } footer: {
                Text("Ends recording by itself after that long without speech.")
            }
            Section {
                Toggle(isOn: $copyWhenFinished) {
                    SettingsLabel("Copy When Finished", symbol: "doc.on.doc.fill", color: .blue)
                }
            } footer: {
                Text("Puts the text on the clipboard when you stop, ready to paste.")
            }
            Section {
                NavigationLink { WordReplacementsView() } label: {
                    LabeledContent {
                        Text(replacementCount == 0 ? "" : "\(replacementCount)")
                    } label: {
                        SettingsLabel("Word Replacements", symbol: "arrow.left.arrow.right", color: .green)
                    }
                }
            } footer: {
                Text("Fixes words it often gets wrong, in the app and the keyboard.")
            }
        }
            .readableColumn()
        .navigationTitle("Dictation")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { replacementCount = Bridge.replacements.count }
    }
}

/// Settings › Dictation › Word Replacements: a word as it's heard and what to write instead, added at the top,
/// listed under it (swipe to delete). Whole words, any capitals; in the app and the keyboard.
private struct WordReplacementsView: View {
    @State private var list = Bridge.replacements
    /// rows swiped to delete, waiting for the confirmation
    @State private var pendingDelete: IndexSet?
    @State private var heard = ""
    @State private var write = ""
    @FocusState private var focus: Field?
    private enum Field { case heard, write }

    private var canAdd: Bool {
        !heard.trimmingCharacters(in: .whitespaces).isEmpty && !write.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        Form {
            Section {
                TextField("Heard", text: $heard)
                    .focused($focus, equals: .heard)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .onSubmit { focus = .write }
                TextField("Write Instead", text: $write)
                    .focused($focus, equals: .write)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit(add)
                Button("Add", systemImage: "plus.circle.fill", action: add)
                    .disabled(!canAdd)
            } footer: {
                Text("Whole words, any capitals. For example: heard \u{201C}hover\u{201D}, write \u{201C}Hovir\u{201D}.")
            }
            if !list.isEmpty {
                Section {
                    ForEach(list) { r in
                        HStack(spacing: 8) {
                            Text(r.from).foregroundStyle(.secondary)
                            Image(systemName: "arrow.right").font(.caption).foregroundStyle(.tertiary)
                            Text(r.to)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .onDelete { pendingDelete = $0 }
                }
            }
        }
            .readableColumn()
        .navigationTitle("Word Replacements")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if !list.isEmpty { EditButton() } }
        .confirmationDialog("Delete this replacement?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let rows = pendingDelete { withAnimation { list.remove(atOffsets: rows) }; Bridge.replacements = list }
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
        Form {
            // the one switch: everything else only matters when it's on
            Section {
                Toggle(isOn: Binding(get: { recordings != .off },
                                     set: { set($0 ? RecordingScope(rawValue: lastScope) ?? .app : .off) })) {
                    SettingsLabel("Keep Recordings", symbol: "waveform", color: .red)
                }
            } footer: {
                Text("Your voice is kept with the text in History, as a voice memo. Listen plays it. It stays on this iPhone.")
            }

            if recordings != .off {
                // where from
                Section {
                    Picker(selection: Binding(get: { recordings }, set: { set($0) })) {
                        Text("Main Screen").tag(RecordingScope.app)
                        Text("Main Screen and Keyboard").tag(RecordingScope.everywhere)
                    } label: {
                        EmptyView()
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("Record From")
                } footer: {
                    if recordings == .everywhere && !Bridge.keyboardHistory {
                        Text("Turn on Input History in Settings › History to keep the keyboard's recordings.")
                    }
                }

                // how: there's no button here, it's the main screen's, held
                Section {
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: "hand.tap.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(Color.red.gradient, in: .rect(cornerRadius: Radius.chip - 2, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Hold the Record Button").font(.headline)
                            Text("On the main screen, touch and hold the record button to record a voice memo. Tap it to stop. It's saved in History with its text.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                } header: {
                    Text("How to Record")
                }
            }
        }
            .readableColumn()
        .navigationTitle("Recordings")
        .navigationBarTitleDisplayMode(.inline)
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
        Form {
            // which two languages: the same chooser as holding Translate on the main screen
            Section {
                NavigationLink {
                    ScrollView { TranslationLanguages() }
                        .background(Color(.systemGroupedBackground))
                        .navigationTitle("Languages")
                        .navigationBarTitleDisplayMode(.inline)
                } label: {
                    LabeledContent {
                        Text(verbatim: pairName)
                    } label: {
                        SettingsLabel("Languages", symbol: "character.bubble", color: .blue)
                    }
                }
            } footer: {
                Text("Also: touch and hold Translate on the main screen.")
            }

            Section {
                Toggle(isOn: Binding(get: { speak }, set: { speak = $0; Bridge.speakTranslation = $0 })) {
                    SettingsLabel("Speak Translation", symbol: "speaker.wave.2", color: .pink)
                }
            } footer: {
                Text("Reads each translation aloud when you stop speaking.")
            }

            LanguagePacksSection()
        }
            .readableColumn()
        .navigationTitle("Translation")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Voice: the one voice that reads everything aloud (translations, web pages, History): the optional natural
/// voice (download, choice, preview, storage) or Apple's.
private struct VoiceSettings: View {
    /// what the natural voice takes on disk (measured when the page opens)
    @State private var usage: Int64?
    @State private var confirmDelete = false
    @ObservedObject private var natural = NaturalVoice.shared
    @ObservedObject private var custom = CustomVoices.shared

    var body: some View {
        Form {
            Section {
                switch natural.status {
                case .notInstalled, .failed:
                    // as the Ukrainian voice's row: Download Voice, its size on the button
                    Button { natural.download() } label: {
                        LabeledContent {
                            Text(natural.status == .notInstalled ? "Get · \(NaturalVoice.downloadMB) MB" : "Try Again")
                                .foregroundStyle(Color.brand)
                        } label: {
                            SettingsLabel("Download Voice", symbol: "waveform.and.person.filled", color: .orange)
                        }
                    }
                    .tint(.primary)
                    if case .failed(let why) = natural.status {
                        Text(why).font(.footnote).foregroundStyle(Color.live)
                    }
                case .downloading(let p):
                    // the bar and the line under it start where the title does, not under the icon
                    Label {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Downloading Natural Voice…")
                            ProgressView(value: p).tint(Color.primary)
                            Text("\(Int(p * 100))% of \(NaturalVoice.downloadMB) MB · keep Hovir open")
                                .font(.caption).foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .padding(.vertical, 2)
                    } icon: {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(Color.orange.gradient, in: .rect(cornerRadius: Radius.chip - 2))
                    }
                case .installed:
                    Toggle(isOn: $natural.enabled) {
                        SettingsLabel("Natural Voice", symbol: "waveform.and.person.filled", color: .orange)
                    }
                    if natural.enabled {
                        Picker(selection: $natural.voice) {
                            ForEach(NaturalVoice.voices, id: \.id) { Text($0.name).tag($0.id) }
                        } label: {
                            SettingsLabel("Voice", symbol: "person.wave.2", color: .teal)
                        }
                        .id(custom.list)  // a voice added or removed: the picker's list again
                        Button {
                            Speaker.shared.speak("Привіт! Я перекладаю те, що ви кажете.", lang: "uk")
                        } label: {
                            LabeledContent {
                                switch natural.engine {
                                case .loading(let p):
                                    HStack(spacing: Space.s) {
                                        ProgressView().controlSize(.small)
                                        Text("Loading · \(Int(p * 100))%")
                                    }
                                    .font(.footnote).foregroundStyle(.secondary)
                                case .failed:
                                    Text("Apple voice").font(.footnote).foregroundStyle(.secondary)
                                default: EmptyView()
                                }
                            } label: {
                                SettingsLabel("Preview", symbol: "play.fill", color: .green)
                            }
                        }
                        .tint(.primary)
                        if case .failed(let why) = natural.engine {
                            Text("Natural voice couldn't start: \(why)")
                                .font(.footnote).foregroundStyle(Color.live)
                        }
                    }
                    LabeledContent {
                        Text(usage.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "…")
                    } label: {
                        SettingsLabel("Storage Used", symbol: "internaldrive", color: .gray)
                    }
                    .task { usage = await Task.detached { NaturalVoice.diskUsage() }.value }
                    // as the Ukrainian voice's: asked first, on the button (a large download to get back)
                    Button("Delete", role: .destructive) { confirmDelete = true }
                        .confirmationDialog("Delete Natural Voice?", isPresented: $confirmDelete, titleVisibility: .visible) {
                            Button("Delete", role: .destructive) { natural.delete() }
                        } message: {
                            Text("You can download it again at any time.")
                        }
                }
            } header: {
                Text("Natural Voice")
            } footer: {
                Text(natural.status == .installed
                     ? "Supertonic 3 by Supertone, running on this iPhone's CPU. The keyboard uses Apple's voices."
                     : "A more natural voice for English and other languages, downloaded once. Runs offline on this iPhone's CPU. Without it, Apple's voices are used. Supertonic 3 by Supertone (OpenRAIL-M).")
            }

            if natural.status == .installed { CustomVoicesSection() }

            UkrainianVoiceSection()
        }
            .readableColumn()
        .navigationTitle("Voice")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { natural.preload() }
    }
}

/// Settings › Voice › Your Voices: Supertonic voice styles the user adds from Files (a .json each: a new speaker
/// for the Natural Voice), checked, named, listed with the model's own in every voice picker; swipe to delete.
private struct CustomVoicesSection: View {
    @ObservedObject private var custom = CustomVoices.shared
    @ObservedObject private var natural = NaturalVoice.shared
    @State private var importing = false
    @State private var picked: URL?
    @State private var name = ""
    @State private var problem: String?
    /// a voice swiped to delete, waiting for the confirmation
    @State private var pendingDelete: CustomVoices.Voice?

    var body: some View {
        Section {
            ForEach(custom.list) { v in
                Button {
                    natural.voice = v.id
                    Speaker.shared.speak("Hello! This is how I sound.", lang: "en")
                } label: {
                    HStack {
                        SettingsLabel(v.name, symbol: "person.crop.circle.badge.plus", color: .indigo)
                        Spacer()
                        if natural.voice == v.id { Image(systemName: "checkmark").foregroundStyle(Color.brand) }
                    }
                }
                .tint(.primary)
            }
            .onDelete { pendingDelete = $0.first.map { custom.list[$0] } }
            Button { importing = true } label: {
                SettingsLabel("Add Voice…", symbol: "plus", color: .indigo)
            }
            .tint(.primary)
        } header: {
            Text("Your Voices")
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

    private static let title = "Enhanced Ukrainian Voice"
    private static let icon = "waveform.badge.mic"

    var body: some View {
        Section {
            switch holos.status {
            case .notInstalled, .failed:
                Button { holos.download() } label: {
                    LabeledContent {
                        Text(holos.status == .notInstalled ? "Get · \(HolosVoice.downloadMB) MB" : "Try Again")
                            .foregroundStyle(Color.brand)
                    } label: {
                        SettingsLabel("Download Voice", symbol: Self.icon, color: .yellow)
                    }
                }
                .tint(.primary)
                if case .failed(let why) = holos.status {
                    Text(why).font(.footnote).foregroundStyle(Color.live)
                }
            case .downloading(let p):
                Label {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Downloading Enhanced Ukrainian Voice…")
                        ProgressView(value: p).tint(Color.primary)
                        Text("\(Int(p * 100))% of \(HolosVoice.downloadMB) MB · keep Hovir open")
                            .font(.caption).foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .padding(.vertical, 2)
                } icon: { SettingsIcon("arrow.down.circle", color: .yellow) }
            case .installed:
                Toggle(isOn: $holos.enabled) {
                    SettingsLabel("Ukrainian Voice", symbol: Self.icon, color: .yellow)
                }
                .onChange(of: holos.enabled) { _, on in if !on { NaturalVoice.shared.dropHolos() } }
                if holos.enabled {
                    Picker(selection: $holos.voice) {
                        ForEach(HolosVoice.voices, id: \.id) { Text($0.name).tag($0.id) }
                    } label: {
                        SettingsLabel("Voice", symbol: "person.wave.2", color: .teal)
                    }
                    Button {
                        Speaker.shared.speak("Привіт! Це новий український голос. Зустріч перенесли на третю годину.", lang: "uk")
                    } label: {
                        LabeledContent {
                            if holos.loading {
                                HStack(spacing: Space.s) {
                                    ProgressView().controlSize(.small)
                                    Text("Loading…")
                                }
                                .font(.footnote).foregroundStyle(.secondary)
                            }
                        } label: {
                            SettingsLabel("Preview", symbol: "play.fill", color: .green)
                        }
                    }
                    .tint(.primary)
                }
                LabeledContent {
                    Text(usage.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "…")
                } label: {
                    SettingsLabel("Storage Used", symbol: "internaldrive", color: .gray)
                }
                .task { usage = await Task.detached { HolosVoice.diskUsage() }.value }
                Button("Delete", role: .destructive) { confirmDelete = true }
                    .confirmationDialog("Delete Enhanced Ukrainian Voice?", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { holos.delete() }
                    } message: {
                        Text("You can download it again at any time.")
                    }
            }
        } header: {
            // the section's name with a small yellow Beta badge, as iOS marks beta features
            HStack(spacing: 6) {
                Text(Self.title.localized)
                Text("Beta")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Color.yellow, in: .capsule)
            }
        } footer: {
            Text("A voice made for Ukrainian: clearer stress, names and numbers. Runs offline on this iPhone and keeps reading with the screen locked. Beta: a few words may still be stressed wrong. HolosTTS by patriotyk.")
        }
    }
}

/// The coloured square icon of a settings row (SettingsLabel's), for rows with their own title.
private struct SettingsIcon: View {
    let symbol: String
    let color: Color
    init(_ symbol: String, color: Color) { self.symbol = symbol; self.color = color }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(color.gradient, in: .rect(cornerRadius: Radius.chip - 2))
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
        Form {
            Section {
                Picker(selection: Binding(get: { layout }, set: { layout = $0; Bridge.keyboardLayout = $0 })) {
                    ForEach(KeyboardLayout.allCases, id: \.self) { Text($0.name).tag($0) }
                } label: {
                    SettingsLabel("Layout", symbol: "keyboard.badge.ellipsis", color: .indigo)
                }
            } footer: {
                Text(layout == .full ? "A complete keyboard with a mic key. Swipe the space bar to switch language, hold it to move the cursor."
                                     : "One big button: tap and speak.")
            }

            if layout == .full { KeyboardLanguagesSection() }

            Section {
                if layout == .full {
                    Picker(selection: Binding(get: { micGrey }, set: { micGrey = $0; Bridge.keyboardMicGrey = $0 })) {
                        Text("Blue").tag(false)
                        Text("Grey").tag(true)
                    } label: {
                        SettingsLabel("Mic Key Color", symbol: "circle.fill", color: .blue)
                    }
                    Toggle(isOn: Binding(get: { keyHaptics }, set: { keyHaptics = $0; Bridge.keyboardHaptics = $0 })) {
                        SettingsLabel("Key Haptics", symbol: "hand.tap", color: .pink)
                    }
                    Toggle(isOn: Binding(get: { autocorrect }, set: { autocorrect = $0; Bridge.keyboardAutocorrect = $0 })) {
                        SettingsLabel("Autocorrect", symbol: "textformat.abc.dottedunderline", color: .red)
                    }
                    // next-word suggestions in the strip when no word is being typed (NextWord)
                    Toggle(isOn: Binding(get: { predictions }, set: { predictions = $0; Bridge.keyboardPredictions = $0 })) {
                        SettingsLabel("Predictive Text", symbol: "text.append", color: .teal)
                    }
                    if predictions {
                        // as every destructive action: red, asked first, with what it means
                        Button(forgotten ? "Learned Words Forgotten" : "Forget Learned Words", role: .destructive) { confirmForget = true }
                            .disabled(forgotten)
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
            } footer: {
                Text("The keyboard types what you say, without translating, all on this iPhone.")
            }

            // the two keyboards iOS lists for Hovir, each a language chosen here or Multilang; add whichever you
            // like in iOS Settings › Keyboards and switch with the globe
            Section {
                SlotKeyboardRow(name: "Hovir Primary", slot: "primary")
                SlotKeyboardRow(name: "Hovir Secondary", slot: "secondary")
            } header: {
                Text("Available Keyboards")
            } footer: {
                // a monochrome globe (the emoji was coloured)
                Text("Pick a language for each. Add keyboards in Settings › General › Keyboard; switch with \(Image(systemName: "globe")).")
            }
        }
            .readableColumn()
        .navigationTitle("Keyboard")
        .navigationBarTitleDisplayMode(.inline)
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
        Section {
            // three (the ones on first), the rest behind Show More
            ForEach(showAll ? available : Array(available.prefix(3)), id: \.self) { code in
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
                // the last one left can't go: the keyboard needs a language
                .disabled(on == [code])
            }
            if available.count > 3 {
                Button {
                    withAnimation(.smooth(duration: 0.3)) { showAll.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text(showAll ? "Show Less" : "Show More")
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .rotationEffect(.degrees(showAll ? 180 : 0))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.brand)
                }
            }
        } header: {
            Text("Languages")
        } footer: {
            Text(available.count < Bridge.languages.filter { !$0.code.isEmpty }.count
                 ? "Swipe the space bar to switch between them. More languages: Settings › Dictation › More Languages."
                 : "Swipe the space bar to switch between them.")
        }
        .onAppear { store.refresh() }
    }

    private func set(_ code: String, _ on: Bool) {
        // never chosen yet: start from all of them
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
        Form {
            Section {
                Toggle(isOn: $saveHistory) {
                    SettingsLabel("Keep History", symbol: "clock.arrow.circlepath", color: .gray)
                }
                if saveHistory {
                    Toggle(isOn: Binding(get: { keyboardHistory }, set: { keyboardHistory = $0; Bridge.keyboardHistory = $0 })) {
                        SettingsLabel("Input History", symbol: "keyboard", color: .gray)
                    }
                }
            } footer: {
                Text(saveHistory ? "Input History keeps what you dictate with the keyboard in other apps. History stays on this iPhone."
                                 : "Nothing you dictate is saved.")
            }

            if !history.items.isEmpty {
                Section {
                    // asked twice: a question on the button, then a warning that nothing comes back
                    Button("Clear History", role: .destructive) { confirmFirst = true }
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
            .readableColumn()
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// iOS Settings-style row label: white symbol on a coloured rounded square.
struct SettingsLabel: View {
    let title: String
    let symbol: String
    let color: Color

    init(_ title: String, symbol: String, color: Color = .brand) {
        self.title = title
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        Label {
            Text(title.localized)
        } icon: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(color.gradient, in: .rect(cornerRadius: Radius.chip - 2))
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
        List(credits) { c in
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack {
                    Text(c.name).font(.headline)
                    Spacer()
                    Text(c.license).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                Text(c.note.localized).font(.subheadline).foregroundStyle(.secondary)
                if let url = URL(string: c.url) {
                    Link(c.url.replacingOccurrences(of: "https://", with: ""), destination: url)
                        .font(.footnote)
                }
            }
            .padding(.vertical, Space.xs)
        }
            .readableColumn()
        .navigationTitle("Acknowledgements")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// One keyboard in Settings › Keyboard › Available Keyboards: its iOS name and what it does.
/// Hovir Primary / Secondary in Settings › Keyboard: its iOS name and the one language it types in, to pick
/// (Ukrainian, English and the downloaded ones).
private struct SlotKeyboardRow: View {
    let name: String
    let slot: String
    @State private var lang = ""

    var body: some View {
        Picker(selection: Binding(get: { lang }, set: { lang = $0; Bridge.setKeyboardLanguage($0, slot: slot) })) {
            ForEach(Bridge.typingLanguagesAll, id: \.self) { Text(verbatim: Bridge.languageName($0)).tag($0) }
            // or Multilang: the languages above, swiped on the space bar
            Text("Multilang").tag(Bridge.multiSlot)
        } label: {
            Text(verbatim: name)
        }
        .onAppear { lang = Bridge.keyboardLanguage(slot: slot) }
    }
}

