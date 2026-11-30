import SwiftUI

/// Language choices, shared with the keyboard's picker.
let languageOptions = Bridge.languages

struct SettingsView: View {
    @EnvironmentObject private var service: DictationService
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("saveHistory") private var saveHistory = true
    @AppStorage("onboarded") private var onboarded = true
    @State private var keyboardReady = Bridge.keyboardReady
    @State private var keyboardLayout = Bridge.keyboardLayout
    @State private var autocorrect = Bridge.keyboardAutocorrect
    @State private var micSound = Bridge.keyboardMicSound
    @State private var speak = Bridge.speakTranslation
    @ObservedObject private var natural = NaturalVoice.shared
    @ObservedObject private var proofreader = Proofreader.shared

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(selection: $service.langs) {
                        ForEach(languageOptions, id: \.code) { Text($0.name).tag($0.code) }
                    } label: {
                        SettingsLabel("Language", symbol: "globe", color: .blue)
                    }
                    Toggle(isOn: Binding(get: { speak }, set: { speak = $0; Bridge.speakTranslation = $0 })) {
                        SettingsLabel("Speak Translation", symbol: "speaker.wave.2", color: .pink)
                    }
                    Toggle(isOn: $saveHistory) {
                        SettingsLabel("Keep History", symbol: "clock.arrow.circlepath", color: .gray)
                    }
                } footer: {
                    Text("Automatic recognizes Ukrainian and English. Translations are read aloud with Apple's voices; better ones can be downloaded in Settings › Accessibility › Spoken Content › Voices.")
                }

                Section {
                    Toggle(isOn: $proofreader.enabled) {
                        SettingsLabel("Fix Mistakes", symbol: "wand.and.sparkles", color: .purple)
                    }
                } footer: {
                    if proofreader.enabled, let why = proofreader.unavailableReason {
                        Text(why).foregroundStyle(Color.live)
                    } else {
                        Text("Each finished phrase is checked by Apple's on-device language model, which fixes misheard words, spelling and punctuation before it is translated. Nothing leaves your iPhone.")
                    }
                }

                Section {
                    switch natural.status {
                    case .notInstalled, .failed:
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
                        VStack(alignment: .leading, spacing: Space.s) {
                            SettingsLabel("Downloading Natural Voice…", symbol: "arrow.down.circle", color: .orange)
                            ProgressView(value: p)
                            Text("\(Int(p * 100))% of \(NaturalVoice.downloadMB) MB · keep Hovir open")
                                .font(.caption).foregroundStyle(.secondary)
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
                        Button("Delete Natural Voice", role: .destructive) { natural.delete() }
                    }
                } header: {
                    Text("Voice")
                } footer: {
                    Text(natural.status == .installed
                         ? "Supertonic 3 by Supertone runs on this iPhone's GPU (Core ML). The keyboard uses Apple's voices."
                         : "A more natural voice for translations, downloaded once (Supertonic 3 by Supertone, OpenRAIL-M). Without it, Apple's voices are used.")
                }

                Section {
                    Picker(selection: Binding(get: { keyboardLayout }, set: { keyboardLayout = $0; Bridge.keyboardLayout = $0 })) {
                        ForEach(KeyboardLayout.allCases, id: \.self) { Text($0.name).tag($0) }
                    } label: {
                        SettingsLabel("Keyboard Layout", symbol: "keyboard.badge.ellipsis", color: .indigo)
                    }
                    Toggle(isOn: Binding(get: { micSound }, set: { micSound = $0; Bridge.keyboardMicSound = $0 })) {
                        SettingsLabel("Mic Sound", symbol: "speaker.wave.1", color: .orange)
                    }
                    if keyboardLayout == .full {
                        Toggle(isOn: Binding(get: { autocorrect }, set: { autocorrect = $0; Bridge.keyboardAutocorrect = $0 })) {
                            SettingsLabel("Autocorrect", symbol: "textformat.abc.dottedunderline", color: .red)
                        }
                    }
                    if keyboardReady {
                        LabeledContent {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.brand)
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
                    Text("Voice Only shows one big button to tap and speak; Full Keyboard is a regular keyboard with a mic key. The keyboard types what you say, without translating. Everything runs on this iPhone. No account, no internet, no audio stored.")
                }

                TipJarSection()

                Section {
                    NavigationLink {
                        AcknowledgementsView()
                    } label: {
                        SettingsLabel("Acknowledgements", symbol: "doc.text", color: .gray)
                    }
                } footer: {
                    Text("Hovir \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") · speech recognition by tinyasr · voice by Supertonic")
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
            }
            .navigationTitle("Settings")
            .onChange(of: scenePhase) { if scenePhase == .active { keyboardReady = Bridge.keyboardReady } }
            .onAppear { natural.preload() }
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
