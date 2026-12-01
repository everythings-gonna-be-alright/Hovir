import AppIntents

/// "Hey Siri, start Hovir", and the action in Shortcuts / the Action button list.
struct HovirShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartSessionIntent(), phrases: ["Start \(.applicationName)", "Turn on \(.applicationName)"],
                    shortTitle: "Start Hovir", systemImageName: "waveform")
        AppShortcut(intent: StopSessionIntent(), phrases: ["Stop \(.applicationName)", "Turn off \(.applicationName)"],
                    shortTitle: "Stop Hovir", systemImageName: "stop.fill")
    }
}
