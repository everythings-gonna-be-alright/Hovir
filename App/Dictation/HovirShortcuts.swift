import AppIntents

/// "Hey Siri, …" and the actions in Shortcuts / the Action button list: dictate, translate into a language, read a
/// page or the clipboard aloud, and the background session for the keyboard (start / stop).
struct HovirShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: DictateIntent(), phrases: ["Dictate with \(.applicationName)", "Take a note with \(.applicationName)"],
                    shortTitle: "Dictate", systemImageName: "mic.fill")
        AppShortcut(intent: TranslateIntent(), phrases: ["Translate into \(\.$language) with \(.applicationName)",
                                                         "Translate with \(.applicationName)"],
                    shortTitle: "Translate", systemImageName: "translate")
        AppShortcut(intent: ReadIntent(), phrases: ["Read with \(.applicationName)", "Read the clipboard with \(.applicationName)"],
                    shortTitle: "Read Aloud", systemImageName: "text.page")
        AppShortcut(intent: StartSessionIntent(), phrases: ["Start \(.applicationName)", "Turn on \(.applicationName)"],
                    shortTitle: "Start Hovir", systemImageName: "waveform")
        AppShortcut(intent: StopSessionIntent(), phrases: ["Stop \(.applicationName)", "Turn off \(.applicationName)"],
                    shortTitle: "Stop Hovir", systemImageName: "stop.fill")
    }
}
