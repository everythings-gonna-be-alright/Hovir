import SwiftUI

/// Language choices, shared with the keyboard's picker.
let languageOptions = Bridge.languages

/// Settings as iOS lays them out: the keyboard's setup first, then one row per area (each showing its current
/// value and opening its own page), support, and about.
struct SettingsView: View {
    @EnvironmentObject private var service: DictationService
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("saveHistory") private var saveHistory = true
    @AppStorage("onboarded") private var onboarded = true
    @State private var keyboardReady = Bridge.keyboardReady
    @ObservedObject private var natural = NaturalVoice.shared

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if keyboardReady {
                        LabeledContent {
                            Label("Ready", systemImage: "checkmark.circle.fill")
                                .labelStyle(.titleAndIcon)
                                .foregroundStyle(Color.brand)
                        } label: {
                            SettingsLabel("Hovir Keyboard", symbol: "keyboard", color: .cyan)
                        }
                    } else {
                        Button { onboarded = false } label: {
                            LabeledContent {
                                Text("Set Up").foregroundStyle(Color.brand)
                            } label: {
                                SettingsLabel("Hovir Keyboard", symbol: "keyboard", color: .cyan)
                            }
                        }
                        .tint(.primary)
                    }
                } footer: {
                    if !keyboardReady {
                        Text("Add the keyboard to dictate in any app.")
                    }
                }

                Section {
                    NavigationLink { DictationSettings() } label: {
                        LabeledContent {
                            Text((languageOptions.first { $0.code == service.langs }?.name ?? "Automatic").localized)
                        } label: {
                            SettingsLabel("Dictation", symbol: "mic.fill", color: .blue)
                        }
                    }
                    NavigationLink { TranslationSettings() } label: {
                        LabeledContent {
                            Text(natural.status == .installed && natural.enabled ? "Natural voice".localized : "Apple voice".localized)
                        } label: {
                            SettingsLabel("Translation", symbol: "translate", color: .green)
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

                #if DEBUG
                // trial of background styles: pick one, go to the Dictate tab and speak
                Section {
                    BackgroundPicker()
                } footer: {
                    Text(verbatim: "Debug only. Try each on the Dictate tab and while speaking.")
                }
                #endif

                TipJarSection()

                Section {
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
            .navigationTitle("Settings")
            .onChange(of: scenePhase) { if scenePhase == .active { keyboardReady = Bridge.keyboardReady } }
            .onAppear { keyboardReady = Bridge.keyboardReady; natural.preload() }
        }
    }
}

// MARK: pages

/// Dictation: the language it listens for, and fixing misheard words.
private struct DictationSettings: View {
    @EnvironmentObject private var service: DictationService
    @ObservedObject private var proofreader = Proofreader.shared

    var body: some View {
        Form {
            Section {
                Picker(selection: $service.langs) {
                    ForEach(languageOptions, id: \.code) { Text($0.name.localized).tag($0.code) }
                } label: {
                    SettingsLabel("Language", symbol: "globe", color: .blue)
                }
            } footer: {
                Text("Automatic recognizes Ukrainian and English. Choosing one is a little more accurate.")
            }
            Section {
                Toggle(isOn: $proofreader.enabled) {
                    SettingsLabel("Fix Mistakes", symbol: "wand.and.sparkles", color: .purple)
                }
            } footer: {
                if proofreader.enabled, let why = proofreader.unavailableReason {
                    Text(why).foregroundStyle(Color.live)
                } else {
                    Text("Apple's on-device language model fixes misheard words, spelling and punctuation in each finished phrase. Nothing leaves your iPhone.")
                }
            }
        }
        .navigationTitle("Dictation")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Translation: reading translations aloud, and the optional natural voice.
private struct TranslationSettings: View {
    @State private var speak = Bridge.speakTranslation
    /// what the natural voice takes on disk (measured when the page opens)
    @State private var usage: Int64?
    @ObservedObject private var natural = NaturalVoice.shared

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { speak }, set: { speak = $0; Bridge.speakTranslation = $0 })) {
                    SettingsLabel("Speak Translation", symbol: "speaker.wave.2", color: .pink)
                }
            } footer: {
                Text("Reads each translation aloud when you stop speaking.")
            }

            Section {
                switch natural.status {
                case .notInstalled, .failed:
                    // the size up front: the download is ~400 MB, but it takes ~1.1 GB once prepared for the GPU
                    Label("Needs about 1.1 GB of storage: a \(NaturalVoice.downloadMB) MB download, prepared for this iPhone's GPU the first time it's used.",
                          systemImage: "externaldrive.badge.exclamationmark")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                    Button { natural.download() } label: {
                        LabeledContent {
                            Text("Download · \(NaturalVoice.downloadMB) MB").foregroundStyle(Color.brand)
                        } label: {
                            SettingsLabel("Natural Voice", symbol: "waveform.and.person.filled", color: .orange)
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
                            ProgressView(value: p)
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
                        Button {
                            Speaker.shared.speak("Привіт! Я перекладаю те, що ви кажете.", lang: "uk")
                        } label: {
                            LabeledContent {
                                switch natural.engine {
                                case .loading(let p):
                                    HStack(spacing: Space.s) {
                                        ProgressView().controlSize(.small)
                                        Text("Loading on GPU · \(Int(p * 100))%")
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
                    Button("Delete Natural Voice", role: .destructive) { natural.delete() }
                }
            } header: {
                Text("Voice")
            } footer: {
                Text(natural.status == .installed
                     ? "Supertonic 3 by Supertone, running on this iPhone's GPU. The keyboard uses Apple's voices."
                     : "A more natural voice, downloaded once (Supertonic 3 by Supertone, OpenRAIL-M). Without it, Apple's voices are used; better ones are in iOS Settings › Accessibility › Spoken Content › Voices.")
            }
        }
        .navigationTitle("Translation")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { natural.preload() }
    }
}

/// Keyboard: its layout and how the keys look, sound and feel.
private struct KeyboardSettings: View {
    @State private var layout = Bridge.keyboardLayout
    @State private var autocorrect = Bridge.keyboardAutocorrect
    @State private var micSound = Bridge.keyboardMicSound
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

            Section {
                Toggle(isOn: Binding(get: { micSound }, set: { micSound = $0; Bridge.keyboardMicSound = $0 })) {
                    SettingsLabel("Recording Sounds", symbol: "speaker.wave.2.fill", color: .orange)
                }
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
                }
            } footer: {
                Text("Recording Sounds plays a short tone when recording starts and stops. The keyboard types what you say, without translating, all on this iPhone.")
            }

            // the three keyboards iOS lists for Hovir: add whichever you like in iOS Settings › Keyboards
            Section {
                KeyboardRow(name: "Hovir Multilang", detail: "English and Ukrainian. Swipe the space bar to switch.")
                KeyboardRow(name: "Hovir English", detail: "English only")
                KeyboardRow(name: "Hovir Українська", detail: "Ukrainian only")
            } header: {
                Text("Available Keyboards")
            } footer: {
                Text("Add in Settings › General › Keyboard › Keyboards.")
            }
        }
        .navigationTitle("Keyboard")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// History: what's kept, and clearing it.
private struct HistorySettings: View {
    @EnvironmentObject private var history: HistoryStore
    @AppStorage("saveHistory") private var saveHistory = true
    @State private var keyboardHistory = Bridge.keyboardHistory
    @State private var confirmClear = false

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
                    Button("Clear History", role: .destructive) { confirmClear = true }
                }
            }
        }
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete all dictations?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Delete All", role: .destructive) { history.clear() }
        } message: {
            Text("This can't be undone.")
        }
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
               note: "Speech recognition library and models, by dkaraush.",
               url: "https://github.com/dkaraush/tinyasr"),
        Credit(name: "YODAS v3", license: "CC BY 3.0",
               note: "Speech data the recognition models were trained on (ESPnet).",
               url: "https://huggingface.co/datasets/espnet/yodas3"),
        Credit(name: "Silero VAD", license: "MIT", note: "Voice activity detection.",
               url: "https://github.com/snakers4/silero-vad"),
        Credit(name: "Supertonic 3", license: "OpenRAIL-M (model) · MIT (code)",
               note: "Natural voice, by Supertone. Downloaded on request; use is subject to its licence's restrictions.",
               url: "https://huggingface.co/Supertone/supertonic-3"),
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
        .navigationTitle("Acknowledgements")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// One keyboard in Settings › Keyboard › Available Keyboards: its iOS name and what it does.
private struct KeyboardRow: View {
    let name: String
    let detail: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: name)
            Text(detail).font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

#if DEBUG
private struct BackgroundPicker: View {
    @AppStorage(AuraStyle.key) private var style = AuraStyle.classic.rawValue

    var body: some View {
        Picker(selection: $style) {
            ForEach(AuraStyle.allCases) { Text(verbatim: $0.name).tag($0.rawValue) }
        } label: {
            SettingsLabel("Background", symbol: "sparkles", color: .purple)
        }
    }
}
#endif
