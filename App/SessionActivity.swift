import ActivityKit
import Foundation

/// Mirrors the session into a Live Activity: started when the mic session opens, updated between
/// Ready/Listening, ended when it closes. Main thread only (DictationService.publish).
final class SessionActivity {
    static let shared = SessionActivity()
    private var activity: Activity<HovirActivityAttributes>?
    private var shown: HovirActivityAttributes.ContentState?

    private init() {
        // left over from a session whose app was killed: that session is gone
        for old in Activity<HovirActivityAttributes>.activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// state: DictationService.State raw value
    func sync(_ state: String) {
        guard state != "off" else { return end() }
        let content = HovirActivityAttributes.ContentState(listening: state == "listening")
        guard content != shown else { return }
        shown = content
        if let activity {
            Task { await activity.update(ActivityContent(state: content, staleDate: nil)) }
        } else {
            // fails if the user turned Live Activities off; the session still works in the foreground
            activity = try? Activity.request(attributes: HovirActivityAttributes(),
                                             content: ActivityContent(state: content, staleDate: nil))
        }
    }

    private func end() {
        guard let activity else { return }
        self.activity = nil
        shown = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}
