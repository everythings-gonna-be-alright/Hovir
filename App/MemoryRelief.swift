import UIKit

/// What the app lets go when iOS warns that memory is short, or when it goes to the background (iOS kills the
/// suspended apps holding the most first; in front, above ~1.6 GB). The speech recognizer (the speech model, ~40 MB
/// and up), the voices (the natural voice ~400 MB, the Ukrainian voice, its stress dictionary, audio prepared ahead)
/// and tinylid's web view. Each loads again by itself on next use; nothing in use is dropped.
enum MemoryRelief {
    enum Reason: String { case warning, background }
    enum Part: String { case recognizer, voices, languageID }

    /// session: the dictation session's state; speaking: something is being read aloud (or prepared to be).
    static func parts(for reason: Reason, session: DictationService.State, speaking: Bool) -> Set<Part> {
        var parts: Set<Part> = []
        // an open session between recordings keeps its recognizer in the background: the keyboard may be
        // dictating through the app; on a warning it goes too (the next press loads it again)
        if session == .off || (session == .idle && reason == .warning) { parts.formUnion([.recognizer, .languageID]) }
        if !speaking { parts.insert(.voices) }
        return parts
    }

    @MainActor static func relieve(_ reason: Reason) {
        let parts = parts(for: reason, session: DictationService.shared.state, speaking: Speaker.shared.phase != .idle)
        if parts.contains(.recognizer) { DictationService.shared.releaseRecognizer() }
        if parts.contains(.voices) { NaturalVoice.shared.releaseMemory() }
        if parts.contains(.languageID) { LanguageID.shared.release() }
        NSLog("Hovir memory: %@, letting go of %@ (%d MB left)", reason.rawValue,
              parts.map(\.rawValue).sorted().joined(separator: ", "), os_proc_available_memory() / 1_048_576)
    }

    /// Called once at launch.
    static func start() {
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { relieve(.warning) }
        }
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { relieve(.background) }
        }
    }
}
