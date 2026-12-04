import AppIntents

// Compiled into both the app and the widget extension. When an intent is in the app target, iOS runs
// perform() in the app's process (launching it in the background if needed); the widget copy only
// lets the Control Center button and Live Activity reference the type. HOVIR_APP = app target only.

/// Opens a mic session without bringing Hovir forward, so the keyboard can dictate in any app.
/// AudioRecordingIntent is what permits starting the mic from the background (iOS 18+). LiveActivityIntent makes
/// iOS run perform() in the app's process wherever it's started: an intent compiled into the widget extension too
/// may otherwise run there, where it does nothing. It does start a Live Activity, as recording requires.
struct StartSessionIntent: AudioRecordingIntent, LiveActivityIntent {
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

