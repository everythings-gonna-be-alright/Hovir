import AppIntents

// Compiled into both the app and the widget extension. When an intent is in the app target, iOS runs
// perform() in the app's process (launching it in the background if needed); the widget copy only
// lets the Control Center button and Live Activity reference the type. HOVIR_APP = app target only.

/// Opens a mic session without bringing Hovir forward, so the keyboard can dictate in any app.
/// AudioRecordingIntent is what permits starting the mic from the background (iOS 18+).
struct StartSessionIntent: AudioRecordingIntent {
    static var title: LocalizedStringResource = "Start Hovir"
    static var description = IntentDescription("Turns on Hovir so its keyboard can dictate in any app.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult {
        #if HOVIR_APP
        try await DictationService.shared.startSessionFromIntent()
        #endif
        return .result()
    }
}

/// Ends the session and frees the mic (Live Activity's Stop button).
struct StopSessionIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Stop Hovir"
    static var description = IntentDescription("Turns Hovir off and releases the microphone.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult {
        #if HOVIR_APP
        DictationService.shared.endSession()
        #else
        // iOS may run the widget's copy instead (seen on the simulator); the app holds the session, so it's alive
        Bridge.post(.end)
        #endif
        return .result()
    }
}

#if HOVIR_APP  // app only: iOS sometimes ran the widget extension's (empty) copy, and the press did nothing
/// The Action Button dictation, like Wispr Flow's: press to start listening in the background, press again to stop.
/// With the Hovir keyboard open in a field it types as you speak; otherwise the text is copied to the clipboard.
/// Returns no value: an AudioRecordingIntent with a value result crashed in AppIntents (assertion at launch).
/// Also a LiveActivityIntent: only that lets an app start a Live Activity from the background ("visibility"
/// error otherwise), and recording from the background requires one.
struct DictateIntent: AudioRecordingIntent, LiveActivityIntent {
    static var title: LocalizedStringResource = "Dictate with Hovir"
    static var description = IntentDescription(
        "Press to start dictating, press again to stop. With the Hovir keyboard open the text is typed in; otherwise it's copied, ready to paste.")
    static var openAppWhenRun = false

    @MainActor
    /// Returns the text on the stop press ("" on the start press), for the shortcut's Copy to Clipboard step:
    /// iOS doesn't let a background app write the clipboard itself (tested: writes "NOT accepted").
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let text = try await DictationService.shared.dictateFromIntent()
        return .result(value: text ?? "")
    }
}
#endif
