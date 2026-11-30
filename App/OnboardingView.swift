import AVFoundation
import SwiftUI

/// Three steps: what it is, microphone, keyboard. The keyboard step completes by itself once the
/// keyboard has run with Full Access (it drops a marker file in the App Group).
struct OnboardingView: View {
    var onDone: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var step = 0
    @State private var micGranted = AVAudioApplication.shared.recordPermission == .granted
    @State private var keyboardReady = Bridge.keyboardReady

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Skip") { onDone() }
                    .glassButtonStyle()
                    .opacity(step < 2 ? 1 : 0)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)

            Group {
                switch step {
                case 0: welcome
                case 1: microphone
                default: keyboard
                }
            }
            .frame(maxHeight: .infinity)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                    removal: .move(edge: .leading).combined(with: .opacity)))
            .id(step)

            HStack(spacing: 8) {
                ForEach(0..<3) { i in
                    Capsule()
                        .fill(i == step ? Color.brand : Color.secondary.opacity(0.3))
                        .frame(width: i == step ? 22 : 8, height: 8)
                }
            }
            .animation(.smooth, value: step)
            .padding(.bottom, 16)

            primaryButton
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
        }
        .onChange(of: scenePhase) {
            guard scenePhase == .active else { return }
            keyboardReady = Bridge.keyboardReady
            micGranted = AVAudioApplication.shared.recordPermission == .granted
        }
        .background(alignment: .top) {
            Aura(active: step == 0, level: 0.25)
                .frame(height: 520)
                .ignoresSafeArea()
        }
        .sensoryFeedback(.success, trigger: keyboardReady)
    }

    // MARK: steps

    private var welcome: some View {
        StepLayout(symbol: "waveform", title: "Meet Hovir",
                   text: "Speak instead of typing, in any app. Recognition runs entirely on your iPhone: no account, no internet, nothing leaves the device.") {
            VStack(alignment: .leading, spacing: 14) {
                Feature(symbol: "lock.shield", text: "Private by design")
                Feature(symbol: "bolt", text: "Faster than real time")
                Feature(symbol: "globe", text: "Українська та English")
            }
        }
    }

    private var microphone: some View {
        StepLayout(symbol: micGranted ? "checkmark.circle" : "mic", title: "Microphone",
                   text: "Hovir listens only while you dictate. Audio is turned into text on this iPhone and then discarded.") {
            EmptyView()
        }
    }

    private var keyboard: some View {
        StepLayout(symbol: keyboardReady ? "checkmark.circle" : "keyboard", title: "Add the Keyboard",
                   text: keyboardReady ? "All set. Switch to Hovir with the globe key in any text field."
                                       : "In Settings, open Keyboards, turn on Hovir and Allow Full Access. Full Access lets the keyboard use the microphone; nothing leaves your iPhone.") {
            if !keyboardReady {
                VStack(alignment: .leading, spacing: 14) {
                    Feature(symbol: "1.circle", text: "Keyboards › Add New Keyboard")
                    Feature(symbol: "2.circle", text: "Choose Hovir")
                    Feature(symbol: "3.circle", text: "Hovir › Allow Full Access")
                    Feature(symbol: "4.circle", text: "Open the keyboard once")
                }
            }
        }
    }

    // MARK: actions

    @ViewBuilder private var primaryButton: some View {
        let title: String = switch step {
        case 0: "Continue"
        case 1: micGranted ? "Continue" : "Allow Microphone"
        default: keyboardReady ? "Start Dictating" : "Open Settings"
        }
        Button {
            primaryAction()
        } label: {
            Text(title.localized).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .glassButtonStyle(prominent: true)
        .controlSize(.large)

        if step == 2 && !keyboardReady {
            Button("I'll do it later") { onDone() }
                .font(.subheadline)
                .padding(.top, 10)
        }
    }

    private func primaryAction() {
        switch step {
        case 0:
            withAnimation(.smooth) { step = 1 }
        case 1 where !micGranted:
            AVAudioApplication.requestRecordPermission { granted in
                DispatchQueue.main.async {
                    micGranted = granted
                    if granted { withAnimation(.smooth) { step = 2 } }
                }
            }
        case 1:
            withAnimation(.smooth) { step = 2 }
        default:
            if keyboardReady {
                onDone()
            } else if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        }
    }
}

private struct StepLayout<Extra: View>: View {
    let symbol: String
    let title: String
    let text: String
    @ViewBuilder var extra: Extra

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            Image(systemName: symbol)
                .font(.system(size: 54, weight: .medium))
                .foregroundStyle(.tint)
                .symbolEffect(.bounce, value: symbol)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 120, height: 120)
                .glass(in: Circle())
            VStack(spacing: 12) {
                Text(title.localized).font(.display)
                Text(text.localized)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 32)
            extra
            Spacer()
        }
    }
}

private struct Feature: View {
    let symbol: String
    let text: String

    var body: some View {
        Label {
            Text(text.localized)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.tint).frame(width: 28)
        }
        .font(.body)
    }
}
