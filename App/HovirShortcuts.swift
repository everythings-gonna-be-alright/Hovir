import AppIntents

/// The one action Hovir offers iOS: Dictate with Hovir, for the Action Button (Settings › Action Button › Shortcut).
struct HovirShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: DictateIntent(), phrases: ["Dictate with \(.applicationName)", "\(.applicationName) dictate"],
                    shortTitle: "Dictate", systemImageName: "mic.fill")
    }
}
