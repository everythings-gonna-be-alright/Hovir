import Foundation

/// Hovir speaks English and Ukrainian. iOS falls back to English for a phone set to Russian; Hovir shows it in
/// Ukrainian instead. Set as the app's own language (iOS Settings › Hovir › Language shows it, and can change
/// it), in each process (app, keyboards, share, widgets) before its first string is looked up.
enum AppLanguage {
    /// "uk" when Russian comes before Ukrainian and English in the phone's languages; else nil (iOS's choice).
    static func override(for preferred: [String]) -> String? {
        for id in preferred {
            switch Locale(identifier: id).language.languageCode?.identifier {
            case "uk", "en": return nil
            case "ru": return "uk"
            default: continue
            }
        }
        return nil
    }

    static func apply() {
        guard let lang = override(for: Locale.preferredLanguages) else { return }
        UserDefaults.standard.set([lang], forKey: "AppleLanguages")
    }
}
