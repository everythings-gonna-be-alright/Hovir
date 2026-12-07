import SwiftUI
import UIKit

/// Touch and hold the Hovir icon: Dictate · New Voice Memo · Translate · Read Clipboard (Info.plist's
/// UIApplicationShortcutItems). iOS hands the choice to the scene's delegate, at launch or while running.
enum QuickActions {
    @MainActor
    static func perform(_ type: String) {
        switch type.split(separator: ".").last.map(String.init) {
        case "dictate":
            Task { _ = try? await DictateIntent().perform() }
        case "memo":
            NotificationCenter.default.post(name: .hovirShowHistory, object: nil)
            MemoRecorder.shared.presenting = true
        case "translate":
            // the languages sheet: the pair to talk in (a tap on Translate there, or in it, starts)
            NotificationCenter.default.post(name: .hovirShowDictate, object: nil)
            NotificationCenter.default.post(name: .hovirShowPairs, object: nil)
        case "read":
            Task { _ = try? await ReadIntent().perform() }
        default:
            break
        }
    }
}

extension Notification.Name {
    /// the History tab in front (a memo is recorded into it)
    static let hovirShowHistory = Notification.Name("hovirShowHistory")
    /// the Dictate tab's languages sheet
    static let hovirShowPairs = Notification.Name("hovirShowPairs")
    /// a dictation from the main screen is final (proofread): Copy When Finished copies it
    static let hovirDictationFinished = Notification.Name("hovirDictationFinished")
}

/// Gives the scenes a delegate of ours, for the icon's menu (the SwiftUI app keeps its windows).
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = QuickActionSceneDelegate.self
        return config
    }

    /// Portrait on phones; iPhone Duo's large inner screen also turns to landscape, an iPad every way (`ReadableLayout`).
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        ReadableLayout.orientations(screen: (window?.windowScene?.screen ?? UIScreen.main).bounds.size,
                                    pad: UIDevice.current.userInterfaceIdiom == .pad)
    }
}

final class QuickActionSceneDelegate: NSObject, UIWindowSceneDelegate {
    /// launched from the menu: once the app's views are up
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let type = options.shortcutItem?.type else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { MainActor.assumeIsolated { QuickActions.perform(type) } }
    }

    /// already running
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        MainActor.assumeIsolated { QuickActions.perform(shortcutItem.type) }
        completionHandler(true)
    }
}
