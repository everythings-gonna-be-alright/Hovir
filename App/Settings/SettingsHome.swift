import AVFAudio
import SwiftUI

// Hovir Settings' main page in Hovir's own look (not iOS Settings' grouped list of coloured tiles, which App Review
// took for a copy of it, 5.2.5): what's ready at the top, then glass cards of rows, each saying in plain words what
// its page holds and what it's set to now.

/// A heading over a card: small capitals, as History's day headings are its dividers.
struct SettingsHeading: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title.localized.uppercased())
            .font(.caption.weight(.semibold))
            .kerning(0.8)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.l)
            .padding(.top, Space.s)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A glass card holding rows (separated by `SettingsDivider`).
struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .frame(maxWidth: .infinity)
            .glass(in: .rect(cornerRadius: Radius.card + 4, style: .continuous))
    }
}

/// A hairline between rows, under their text (not their glyph).
struct SettingsDivider: View {
    var body: some View {
        Divider().padding(.leading, SettingsRow<EmptyView>.textInset)
    }
}

/// A row: its glyph in Hovir's colour for it (no tile), its name, a line on what it holds, its current value.
struct SettingsRow<Value: View>: View {
    static var textInset: CGFloat { 16 + 28 + 14 }

    let title: String
    var detail: String?
    let symbol: String
    var color: Color = .brand
    var chevron = true
    @ViewBuilder var value: Value

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title.localized).foregroundStyle(.primary)
                if let detail {
                    Text(detail.localized)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: Space.s)
            value
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 56)
        .contentShape(.rect)
    }
}

extension SettingsRow where Value == EmptyView {
    init(title: String, detail: String? = nil, symbol: String, color: Color = .brand, chevron: Bool = true) {
        self.init(title: title, detail: detail, symbol: symbol, color: color, chevron: chevron) { EmptyView() }
    }
}

/// A row's press: a highlight across it while held (as History's cards).
struct SettingsRowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.primary.opacity(configuration.isPressed ? 0.08 : 0))
            .animation(configuration.isPressed ? nil : .easeOut(duration: 0.3), value: configuration.isPressed)
    }
}

/// What's ready and what's left, at the top: the keyboard, the microphone, the natural voice. What's left has its
/// one button right there.
struct SetupStatusCard: View {
    let keyboardReady: Bool
    @ObservedObject private var natural = NaturalVoice.shared
    @State private var mic = AVAudioApplication.shared.recordPermission
    @Environment(\.scenePhase) private var scenePhase

    init(keyboardReady: Bool) { self.keyboardReady = keyboardReady }

    private var voiceReady: Bool { natural.status == .installed }
    private var allReady: Bool { keyboardReady && mic == .granted && voiceReady }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.m) {
                Image(systemName: allReady ? "checkmark.seal.fill" : "sparkles")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(allReady ? HistoryView.color(.conversation) : Color.brand)
                    .symbolEffect(.bounce, value: allReady)
                VStack(alignment: .leading, spacing: 2) {
                    Text(allReady ? "Ready to dictate".localized : "Almost ready".localized)
                        .font(.title3.weight(.bold))
                    Text(allReady ? "Everything is set up on this iPhone.".localized
                                  : "A step or two left to get the most out of Hovir.".localized)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(spacing: Space.s) {
                item("Hovir Keyboard", symbol: "keyboard", ready: keyboardReady,
                     state: keyboardReady ? "Ready" : "Not added yet", action: "Set Up") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                item("Microphone", symbol: "mic", ready: mic == .granted,
                     state: mic == .granted ? "Allowed" : "Not allowed yet", action: mic == .denied ? "Set Up" : "Allow") {
                    if mic == .undetermined {
                        AVAudioApplication.requestRecordPermission { _ in
                            Task { @MainActor in mic = AVAudioApplication.shared.recordPermission }
                        }
                    } else if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                voiceItem
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(in: .rect(cornerRadius: Radius.card + 4, style: .continuous))
        .onChange(of: scenePhase) { if scenePhase == .active { mic = AVAudioApplication.shared.recordPermission } }
        .animation(.smooth, value: allReady)
    }

    /// The natural voice: downloaded, downloading (how far), or Get (its page, where it downloads).
    @ViewBuilder private var voiceItem: some View {
        if case .downloading(let p) = natural.status {
            line("Natural voice", symbol: "waveform.and.person.filled", ready: false,
                 state: String(format: "Downloading · %lld%%".localized, Int(p * 100))) { EmptyView() }
        } else {
            line("Natural voice", symbol: "waveform.and.person.filled", ready: voiceReady,
                 state: voiceReady ? "Downloaded" : "Not downloaded") {
                if !voiceReady {
                    NavigationLink { VoiceSettings() } label: { Text("Get") }
                        .font(.subheadline.weight(.semibold))
                        .glassButtonStyle()
                        .controlSize(.small)
                }
            }
        }
    }

    private func item(_ title: String, symbol: String, ready: Bool, state: String, action: String,
                      perform: @escaping () -> Void) -> some View {
        line(title, symbol: symbol, ready: ready, state: state) {
            if !ready {
                Button(action.localized, action: perform)
                    .font(.subheadline.weight(.semibold))
                    .glassButtonStyle()
                    .controlSize(.small)
            }
        }
    }

    private func line<Action: View>(_ title: String, symbol: String, ready: Bool, state: String,
                                    @ViewBuilder action: () -> Action) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: ready ? "checkmark.circle.fill" : symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(ready ? HistoryView.color(.conversation) : Color.secondary)
                .frame(width: 24)
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 1) {
                Text(title.localized).font(.subheadline.weight(.semibold))
                Text(state.localized).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: Space.s)
            action()
        }
        .accessibilityElement(children: .contain)
    }
}
