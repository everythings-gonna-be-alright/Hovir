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
        if let activity, activity.activityState == .active {
            guard content != shown else { return }
            shown = content
            Task { await activity.update(ActivityContent(state: content, staleDate: nil)) }
        } else {
            // none yet, or ended by the system/user: start one (again). Fails if Live Activities are off for
            // Hovir; the session still works in the foreground then.
            activity = nil
            do {
                activity = try Activity.request(attributes: HovirActivityAttributes(),
                                                content: ActivityContent(state: content, staleDate: nil))
                shown = content  // only once it's really shown: a failed request is retried next time
            } catch {
                shown = nil
                NSLog("Hovir Live Activity request failed: %@", String(describing: error))
            }
        }
    }

    /// Whether the Live Activity is up. Background recording from the Action Button requires it: iOS
    /// terminates an AudioRecordingIntent that records without one.
    var isRunning: Bool { activity?.activityState == .active }

    /// Live Activities allowed for Hovir (Settings › Hovir › Live Activities).
    static var enabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    private func end() {
        guard let activity else { return }
        self.activity = nil
        shown = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}
