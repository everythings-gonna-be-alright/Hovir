import AVFAudio
import SwiftUI

/// On the main screen when the welcome tour was skipped and setup isn't done: the microphone and the keyboard
/// (with Full Access), each one tap away. Not after a finished tour (it covered the same steps, voices too):
/// the two never repeat each other. Gone once both are done.
struct SetupCard: View {
    @AppStorage("tourSkipped") private var tourSkipped = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var mic = AVAudioApplication.shared.recordPermission
    @State private var keyboard = Bridge.keyboardReady

    /// what the card would ask for (the keyboard check banner waits until it's done)
    static var needed: Bool {
        UserDefaults.standard.bool(forKey: "tourSkipped")
            && (AVAudioApplication.shared.recordPermission != .granted || !Bridge.keyboardReady)
    }

    var body: some View {
        if tourSkipped && (mic != .granted || !keyboard) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Set up Hovir")
                    .font(.headline)
                    .padding(.bottom, 10)
                step(done: mic == .granted, title: "Microphone", detail: "To hear you.", action: mic == .denied ? "Settings" : "Allow") {
                    if mic == .denied { openSettings() } else {
                        AVAudioApplication.requestRecordPermission { _ in
                            DispatchQueue.main.async { mic = AVAudioApplication.shared.recordPermission }
                        }
                    }
                }
                Divider().padding(.leading, 34)
                step(done: keyboard, title: "Hovir Keyboard",
                     detail: "Keyboards › Hovir Primary, then Allow Full Access.", action: "Settings") { openSettings() }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Color.primary.opacity(0.05)))
            .onChange(of: scenePhase) { if scenePhase == .active { refresh() } }
            .onAppear { refresh() }
            .transition(.opacity)
        }
    }

    private func refresh() {
        mic = AVAudioApplication.shared.recordPermission
        keyboard = Bridge.keyboardReady
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }

    /// A step: done (a green check, dimmed) or to do (a circle and its button).
    private func step(done: Bool, title: LocalizedStringKey, detail: LocalizedStringKey, action: LocalizedStringKey?,
                      perform: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(done ? Color.green : Color.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
            .opacity(done ? 0.5 : 1)
            Spacer(minLength: 8)
            if !done, let action {
                // neutral, as every button inside a card (docs/UI.md): not Hovir's blue
                Button(action: perform) { Text(action).font(.subheadline.weight(.semibold)) }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .tint(.primary)
                    .controlSize(.small)
            } else if !done {
                ProgressView().controlSize(.small)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(done ? .isSelected : [])
    }
}

/// On the main screen after an update, until the keyboard has run with Full Access again: iOS sometimes drops
/// it in an update, and then the keyboard's mic can't record. Says how to check; dismissable for this install.
struct KeyboardCheckBanner: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var show = Bridge.keyboardNeedsCheck
    @AppStorage("keyboardCheckDismissed") private var dismissedFor = ""
    /// swiped sideways: the card follows the finger; far enough (or flicked), it's dismissed
    @State private var drag: CGFloat = 0

    private func dismiss() { withAnimation(.smooth) { dismissedFor = Bundle.main.bundleURL.path } }

    /// the ×: the card slides off to the left (as swiped away), then it's gone
    private func closeLeft() {
        withAnimation(.smooth(duration: 0.3)) { drag = -500 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { dismiss(); drag = 0 }
    }

    var body: some View {
        if show && dismissedFor != Bundle.main.bundleURL.path {
            HStack(alignment: .top, spacing: 12) {
                // the keyboard as Settings draws it, a white symbol on a circle: grey, not a colour (a note to check,
                // dismissable: it shouldn't pull the eye from the mic), no badge on it
                SettingsGlyph(symbol: "keyboard.fill", color: SettingsTint.grey)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Check the Hovir Keyboard")
                        .font(.subheadline.weight(.semibold))
                        .padding(.trailing, 24)  // clear of the ×
                        .frame(minHeight: SettingsGlyph.size)  // its middle level with the circle's
                    Text("After an update iOS can turn off its Full Access. If the keyboard's mic doesn't work, turn Allow Full Access off and on.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    // the one thing to do: neutral, as every button inside a card (docs/UI.md), not Hovir's blue
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .tint(.primary)
                    .controlSize(.small)
                    .padding(.top, 10)
                }
                Spacer(minLength: 0)
            }
            .overlay(alignment: .topTrailing) {
                // the ×: a small grey circle (as iOS's close buttons), a finger-sized target around it
                Button(action: closeLeft) {
                    // plain grey (in a button, .secondary is a shade of its tint: it came out blue)
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color(.secondaryLabel))
                        .frame(width: 26, height: 26)
                        .background(Color.primary.opacity(0.08), in: .circle)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .offset(x: 9, y: -7)
                .accessibilityLabel("Dismiss")
            }
            .padding(16)
            // Liquid Glass over the main screen's light, as Settings' cards
            .glass(in: .rect(cornerRadius: Radius.card, style: .continuous))
            // swipe it away, either side, as a notification
            .offset(x: drag)
            .opacity(1 - min(abs(drag) / 300, 0.6))
            .gesture(DragGesture(minimumDistance: 12)
                .onChanged { v in if abs(v.translation.width) > abs(v.translation.height) { drag = v.translation.width } }
                .onEnded { v in
                    let flung = abs(v.predictedEndTranslation.width) > 200
                    if abs(drag) > 100 || flung {
                        withAnimation(.smooth(duration: 0.25)) { drag = drag < 0 ? -500 : 500 }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { dismiss(); drag = 0 }
                    } else {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { drag = 0 }
                    }
                })
            .accessibilityAction(named: "Dismiss", dismiss)
            // the keyboard ran with Full Access since (back from Settings or from another app): gone
            .onChange(of: scenePhase) { if scenePhase == .active { withAnimation { show = Bridge.keyboardNeedsCheck } } }
            .transition(.opacity)
        }
    }
}
