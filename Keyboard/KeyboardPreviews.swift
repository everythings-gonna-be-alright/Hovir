#if DEBUG
import SwiftUI

// Xcode canvas previews of the keyboard (Editor › Canvas, ⌥⌘↩). Edit KeyboardView.swift and the canvas redraws
// in a second: no build, no install. Visual only: touches go through KeyTouchSurface, which isn't in a preview.
// Real-device effects (the space iOS adds above the keyboard after a switch) are simulated with `compensation`.

/// A keyboard as the system shows it: phone width, its own height, on the keyboard backdrop.
private struct KeyboardCanvas: View {
    let layout: KeyboardLayout
    let compensation: CGFloat
    @StateObject private var model: KeyboardModel

    /// - compensation: space iOS adds above after a keyboard switch (KeyboardViewController.switchBackCompensation is 7)
    init(layout: KeyboardLayout = .full, lang: String = "en", page: String? = nil,
         suggestions: [KeyboardModel.Suggestion] = [], listening: Bool = false, compensation: CGFloat = 0) {
        self.layout = layout
        self.compensation = compensation
        UserDefaults.standard.set(lang, forKey: "typingLang")
        // all state set before the keyboard first draws (its onAppear reads previewPage)
        _model = StateObject(wrappedValue: {
            let m = KeyboardModel(controller: KeyboardViewController())
            m.layout = layout
            m.hasFullAccess = true
            m.needsGlobe = false
            m.topCompensation = compensation
            m.previewPage = page
            m.previewListening = listening
            m.setPreviewSuggestions(suggestions)
            return m
        }())
    }

    var body: some View {
        KeyboardView(model: model)
            .frame(width: 402, height: (layout == .full ? KeyboardView.fullHeight : KeyboardView.voiceHeight) - compensation)
            .background(Color(uiColor: .secondarySystemBackground))
    }
}

private let sample: [KeyboardModel.Suggestion] = [
    .init(text: "tomor", kind: .verbatim), .init(text: "tomorrow", kind: .correction), .init(text: "tomorrow's", kind: .completion),
]

#Preview("Full · English", traits: .sizeThatFitsLayout) {
    KeyboardCanvas(suggestions: sample).preferredColorScheme(.dark)
}

#Preview("Full · English · light", traits: .sizeThatFitsLayout) {
    KeyboardCanvas(suggestions: sample).preferredColorScheme(.light)
}

#Preview("Full · Українська", traits: .sizeThatFitsLayout) {
    KeyboardCanvas(lang: "uk").preferredColorScheme(.dark)
}

#Preview("Recording", traits: .sizeThatFitsLayout) {
    KeyboardCanvas(listening: true).preferredColorScheme(.dark)
}

#Preview("After a keyboard switch", traits: .sizeThatFitsLayout) {
    KeyboardCanvas(suggestions: sample, compensation: 7).preferredColorScheme(.dark)
}

#Preview("Emoji", traits: .sizeThatFitsLayout) {
    KeyboardCanvas(page: "emoji").preferredColorScheme(.dark)
}

#Preview("Voice Only", traits: .sizeThatFitsLayout) {
    KeyboardCanvas(layout: .voice).preferredColorScheme(.dark)
}
#endif
