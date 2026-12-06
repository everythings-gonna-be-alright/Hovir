import ActivityKit
import Foundation

/// Mirrors the session into a Live Activity: started when the mic session opens, updated between
/// Ready/Listening, ended when it closes. Its own serial queue: asking iOS for a Live Activity holds the caller
/// 10–30 ms, which on the main thread was a hitch at every press of the mic.
final class SessionActivity: @unchecked Sendable {
    static let shared = SessionActivity()
    /// the queue: activity and shown are only touched on it
    private let queue = DispatchQueue(label: "hovir.live-activity", qos: .userInitiated)
    private var activity: Activity<HovirActivityAttributes>?
    private var shown: HovirActivityAttributes.ContentState?

    private init() {
        // left over from a session whose app was killed: that session is gone
        for old in Activity<HovirActivityAttributes>.activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// state: DictationService.State raw value. Returns at once; the activity follows, in order.
    func sync(_ state: String) {
        queue.async { self.apply(state) }
    }

    /// As sync, but done before it returns: the Action Button's path, where iOS only allows recording in the
    /// background once the Live Activity is up.
    func syncNow(_ state: String) {
        queue.sync { apply(state) }
    }

    private func apply(_ state: String) {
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
    var isRunning: Bool { queue.sync { activity?.activityState == .active } }

    /// Live Activities allowed for Hovir (Settings › Hovir › Live Activities).
    static var enabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    private func end() {
        guard let activity else { return }
        self.activity = nil
        shown = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}
