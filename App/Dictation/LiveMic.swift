import SwiftUI

/// The mic's level and the words so far (DictationService.live): main thread only.
final class LiveMic: ObservableObject {
    @Published var level: Float = 0
    /// recent levels for the waveform, newest last
    @Published var levels: [Float] = []
    @Published var committed = ""
    @Published var partial = ""
}

/// Redrawn with the mic's level and words (LiveMic) on its own: the screen around it isn't.
struct WithLive<Content: View>: View {
    @ObservedObject var live: LiveMic
    @ViewBuilder let content: (LiveMic) -> Content
    var body: some View { content(live) }
}
