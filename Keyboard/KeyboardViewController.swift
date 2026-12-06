import AudioToolbox
import SwiftUI
import UIKit

/// The keyboard is a thin client: iOS gives keyboard extensions no microphone and ~50-70 MB of memory,
/// so the Hovir app records and transcribes; this only starts/stops it and inserts the text.
/// Which one-language keyboard this is ("primary": Hovir Primary, "secondary": Hovir Secondary, from its
/// Info.plist).
let keyboardSlot = Bundle.main.object(forInfoDictionaryKey: "HovirSlot") as? String

/// The language a one-language keyboard types and dictates in (chosen in the app, read again each time the
/// keyboard appears); nil when it's set to Multilang (its space bar swipes between the languages).
var keyboardFixedLanguage: String? = slotLanguage()

/// the slot's language; nil: set to Multilang
func slotLanguage() -> String? {
    guard let slot = keyboardSlot else { return nil }
    let l = Bridge.keyboardLanguage(slot: slot)
    return l == Bridge.multiSlot ? nil : l
}

final class KeyboardViewController: UIInputViewController {
    private lazy var model = KeyboardModel(controller: self)
    private var height: NSLayoutConstraint!
    private var hostView: UIView?
    /// appearing (a switch from another keyboard with the globe): iOS resizes us inside its own animation, and
    /// the keys, laid out within it, slid up from below and wobbled as the height settled. Until shortly after
    /// we're on screen, our content is laid out outside any animation: drawn in place at once.
    private var appearing = false

    override func viewDidLoad() {
        AppLanguage.apply()  // Russian phone: Ukrainian (before the keyboard's first string)
        super.viewDidLoad()
        // system input clicks only play for an input view that opts in (UIInputViewAudioFeedback)
        inputView = ClickableInputView(frame: .zero, inputViewStyle: .keyboard)
        inputView?.isMultipleTouchEnabled = true  // every view on the way must allow a second finger
        // size from our own height constraint (iOS otherwise kept ~15 pt of extra keyboard background above us
        // after a keyboard switch, so the suggestion strip looked bigger than on the first appearance)
        (inputView as? UIInputView)?.allowsSelfSizing = true
        view.isMultipleTouchEnabled = true

        let host = UIHostingController(rootView: KeyboardView(model: model))
        // the keyboard lays out in its full box, always: iOS reports different safe-area insets on different
        // appearances (first show vs back via the globe), which moved the keys inside a same-size keyboard
        host.safeAreaRegions = []
        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.view.backgroundColor = UIColor(white: 0.5, alpha: 0.002)  // see KeyTouchSurface: never fully transparent
        host.view.isMultipleTouchEnabled = true
        hostView = host.view
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
        view.addSubview(model.web.webView)  // must be in the window for WebKit to run audio
        // the full layout's keys: one UIKit multi-touch surface above SwiftUI (see KeyTouchSurface)
        model.touch.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(model.touch)
        // The keyboard's height: right from the start (the first appearance was sized from the voice layout's
        // 150 pt), and at 999 so iOS's own sizing doesn't override it on later appearances (extra height ended
        // up as a taller suggestion strip).
        model.layout = Bridge.keyboardLayout
        height = view.heightAnchor.constraint(equalToConstant: Self.height(for: model.layout))  // see wantedHeight
        height.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            model.touch.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            model.touch.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            model.touch.topAnchor.constraint(equalTo: view.topAnchor),
            model.touch.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            height,
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        appearing = true
        model.loadMemory()  // what the user types after which words (a reset in the app's Settings is seen here)
        // its language may have been changed in the app since
        keyboardFixedLanguage = slotLanguage()
        model.fixedLanguage = keyboardFixedLanguage
        super.viewWillAppear(animated)
        // WebKit's audio running while the keyboard is up: a press then opens the mic in ~70 ms, not ~0.8 s
        if model.hasFullAccess { model.web.wake() }
        #if DEBUG
        currentDocument = Self.documentID(of: textDocumentProxy)
        let doc = currentDocument?.uuidString.prefix(8) ?? "nil"
        KeyTouchSurface.debug("APPEAR animated \(animated) doc \(doc) lastDoc \(UserDefaults.standard.string(forKey: "lastDoc") ?? "-") hasText \(textDocumentProxy.hasText) window \(view.window != nil)")
        let mode = textDocumentProxy.documentInputMode
        KeyTouchSurface.debug("APPEAR inputMode \(mode?.primaryLanguage ?? "nil") \(mode.map { String(describing: $0) } ?? "nil") self \(textInputMode?.primaryLanguage ?? "nil") active \(UITextInputMode.activeInputModes.count)")
        #endif
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        model.needsGlobe = needsInputModeSwitchKey
        model.hasFullAccess = hasFullAccess
        // the keyboard's own defaults (readable without Full Access, unlike the App Group): it had Full Access
        // before. Off now with the switch still on in Settings happens after the app is reinstalled (an iOS quirk):
        // say to switch it off and on, not to "turn it on"
        if hasFullAccess { UserDefaults.standard.set(true, forKey: "hadFullAccess") }
        model.accessReset = !hasFullAccess && UserDefaults.standard.bool(forKey: "hadFullAccess")
        if hasFullAccess { Bridge.markKeyboardReady() }  // lets the app's onboarding finish by itself
        model.langs = Bridge.langs
        model.layout = Bridge.keyboardLayout
        model.haptics = Bridge.keyboardHaptics
        model.micGrey = Bridge.keyboardMicGrey
        FullKeyboard.glassKeys = !Bridge.keyboardClassicKeys
        model.glassKeys = FullKeyboard.glassKeys
        // back in the same text field after a keyboard switch: iOS adds space above us (see switchBackPadding);
        // a switch from another keyboard in a new field is detected in viewDidLayoutSubviews
        currentDocument = Self.documentID(of: textDocumentProxy)  // fresh each appearance
        let sameField = currentDocument != nil && Self.lastDocument == currentDocument
        model.topCompensation = sameField && model.layout == .full && !Self.isLandscape ? Self.switchBackCompensation : 0
        firstInterimHeight = nil
        height.constant = wantedHeight()
        model.touch.isHidden = model.layout != .full  // the voice layout uses ordinary SwiftUI buttons
        #if DEBUG
        model.readPreviewState()
        #endif
        model.refresh()
        model.contextTick &+= 1
        #if DEBUG
        KeyTouchSurface.debug("spell checker languages: \(UITextChecker.availableLanguages.joined(separator: ","))")
        #endif
    }

    /// iOS's own edge gestures (home bar, app switching) get the first look at touches near the screen edges
    /// and can hold or swallow them; a keyboard's keys reach those edges.
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }

    private static func height(for layout: KeyboardLayout) -> CGFloat {
        layout == .full ? KeyboardView.fullHeight : KeyboardView.voiceHeight
    }

    /// The text field our keyboard last left (process-wide: iOS makes a new controller for every appearance).
    private static var lastDocument: UUID?
    /// The field this appearance is in.
    private var currentDocument: UUID?

    /// Landscape: iOS adds no space above a keyboard after a switch there (measured), so no compensation.
    private static var isLandscape: Bool {
        let b = UIScreen.main.bounds
        return b.width > b.height
    }

    /// The proxy's documentIdentifier, or nil. Swift declares it non-optional, but iOS hands back nil at times
    /// (while the keyboard is going away): reading it directly crashed the keyboard there, and after enough
    /// crashes iOS stopped loading it.
    private static func documentID(of proxy: UITextDocumentProxy) -> UUID? {
        let sel = NSSelectorFromString("documentIdentifier")
        guard let obj = proxy as? NSObject, obj.responds(to: sel),
              let value = obj.perform(sel)?.takeUnretainedValue() as? NSUUID else { return nil }
        return value as UUID
    }
    /// Measured on device (iOS 26/27): after a switch away and back within one text field, iOS keeps this much
    /// of the other keyboard's area above ours, outside our window. Known iOS issue, no API to see or remove it.
    private static let switchBackPadding: CGFloat = 17
    /// How much of that we take back by shrinking: all of it, so the keyboard is as tall after a switch back as
    /// when first opened (the strip's mic gets smaller then to fit; see FullKeyboard.stripMic).
    private static let switchBackCompensation: CGFloat = switchBackPadding

    /// Height to ask for: on returning to the same field after a keyboard switch, less by the padding iOS adds,
    /// so the keyboard looks the same as when it was shown first.
    private func wantedHeight() -> CGFloat {
        Self.height(for: model.layout) - model.topCompensation + model.extraHeight
    }

    /// Re-applies the height (emoji search makes the keyboard taller while it's open).
    func applyHeight() { height?.constant = wantedHeight() }

    override func updateViewConstraints() {
        super.updateViewConstraints()
        height?.constant = wantedHeight()  // iOS calls this around every (re)appearance
    }

    /// The first height iOS gives us on the way to ours (it starts at full screen): 216 pt, its default, when
    /// we are the field's first keyboard; the previous keyboard's height (e.g. the system's 226) when we took
    /// over from one. Taking over, iOS keeps the same extra space above us as after a switch back.
    private var firstInterimHeight: CGFloat?
    private static let freshKeyboardHeight: CGFloat = 216
    /// the last height this keyboard settled at (kept across keyboard processes: iOS restarts them)
    private static var lastSettledHeight: CGFloat {
        get { CGFloat(UserDefaults.standard.double(forKey: "lastSettledHeight")) }
        set { if abs(newValue - lastSettledHeight) > 0.5 { UserDefaults.standard.set(Double(newValue), forKey: "lastSettledHeight") } }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        // landscape: the keyboard 12% smaller (KeyboardView.scale; FullKeyboard shrinks keys, not the strip)
        let screen = view.window?.windowScene?.screen.bounds ?? UIScreen.main.bounds
        let scale: CGFloat = screen.width > screen.height ? 0.88 : 1
        if scale != KeyboardView.scale {
            if scale < 1 { model.topCompensation = 0 }  // no switch-back space in landscape
            KeyboardView.scale = scale
            model.scale = scale  // re-render with the new metrics
            height?.constant = wantedHeight()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if appearing, let hostView {
            // the keys straight to where they go, not along iOS's resize animation
            UIView.performWithoutAnimation {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                hostView.layoutIfNeeded()
                hostView.layer.removeAllAnimations()
                hostView.layer.sublayers?.forEach { $0.removeAllAnimations() }
                CATransaction.commit()
            }
        }
        let h = view.bounds.height
        // Only while appearing: once we're at our own height (no interim from another keyboard), the check is
        // done, so our later resizes (emoji page, search) aren't mistaken for one.
        if firstInterimHeight == nil, h > 0, h < 500, abs(h - (height?.constant ?? 0)) <= 0.5 {
            firstInterimHeight = h
        }
        if firstInterimHeight == nil, h > 0, h < 500, abs(h - (height?.constant ?? 0)) > 0.5 {
            firstInterimHeight = h
            // our own last height (e.g. closed on the emoji page) isn't another keyboard: iOS reuses it
            let ours = abs(h - Self.lastSettledHeight) < 0.5
            if h != Self.freshKeyboardHeight, !ours, model.layout == .full, model.topCompensation == 0, !Self.isLandscape {
                // in one step, not animated: this second height change (just after iOS's own) was the shake left
                // after a switch
                UIView.performWithoutAnimation {
                    var t = Transaction(); t.disablesAnimations = true
                    withTransaction(t) { model.topCompensation = Self.switchBackCompensation }
                    height?.constant = wantedHeight()
                    view.superview?.layoutIfNeeded()
                    hostView?.layoutIfNeeded()
                }
                KeyTouchSurface.debug("took over from another keyboard (interim \(h)): compensating")
            }
        }
        // remember the height we settle at: iOS starts our next appearance from it
        if h > 0, h < 500, abs(h - (height?.constant ?? 0)) < 0.5 { Self.lastSettledHeight = h }
        #if DEBUG
        KeyTouchSurface.debug("layout: view height \(view.bounds.height), wanted \(height?.constant ?? -1), safe area \(view.safeAreaInsets)")
        var chain: [String] = []
        var v: UIView? = view
        while let x = v {
            chain.append("\(type(of: x)) \(x.frame.integral) inWin \(x.convert(x.bounds, to: nil).integral)")
            v = x.superview
        }
        KeyTouchSurface.debug("frames: " + chain.joined(separator: " | ") + " | window \(view.window?.bounds.integral ?? .zero) screen \(view.window?.screen.bounds.integral ?? .zero)")
        #endif
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // the height settles just after (the switch-back compensation): then our own animations again
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.appearing = false }
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        // iOS wraps the keyboard in container views and a hosted window: multi-touch off, and system gesture
        // recognizers that hold a touch's began until they give up. A second finger arrived only after the first
        // lifted (fast two-thumb typing lost keys), and keys near the edges felt dead. Undo both along the chain.
        var container: UIView? = view
        var log: [String] = []
        while let v = container {
            v.isMultipleTouchEnabled = true
            for g in v.gestureRecognizers ?? [] {
                log.append("\(type(of: v)).\(type(of: g))(db:\(g.delaysTouchesBegan ? 1 : 0),de:\(g.delaysTouchesEnded ? 1 : 0),c:\(g.cancelsTouchesInView ? 1 : 0))")
                g.delaysTouchesBegan = false
                g.delaysTouchesEnded = false
            }
            container = v.superview
        }
        KeyTouchSurface.debug("recognizers: " + log.joined(separator: ", "))
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        model.contextTick &+= 1
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if !model.listening { model.web.sleep() }
        #if DEBUG
        let doc = String(currentDocument?.uuidString.prefix(8) ?? "nil")
        UserDefaults.standard.set(doc, forKey: "lastDoc")
        KeyTouchSurface.debug("DISAPPEAR animated \(animated) doc \(doc)")
        #endif
        model.saveMemory()
        model.touch.disconnect()  // the key callbacks hold the keyboard view (and through it the model): let go
        Self.lastDocument = currentDocument  // read on appear: on the way out the proxy can have none
        model.web.stop()  // never leave the mic open behind a hidden keyboard
    }

    /// Extensions can't call UIApplication.open, and keyboards have no extensionContext.open. The usual
    /// workaround (Wispr Flow & co.): walk the responder chain to the UIApplication and call
    /// open(_:options:completionHandler:) through the runtime. Unsupported API; may break in a future iOS.
    func openHostApp(listen: Bool) {
        guard let url = URL(string: "\(Bridge.urlScheme)://start?listen=\(listen ? 1 : 0)") else { return }
        // Same selector on UIScene (reached first on iOS 26+) and UIApplication, but different option types:
        // UIScene wants UISceneOpenExternalURLOptions, UIApplication an NSDictionary. Wrong type = crash.
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let r = responder {
            if r.responds(to: selector), let imp = r.method(for: selector) {
                typealias Open = @convention(c) (AnyObject, Selector, NSURL, AnyObject?, AnyObject?) -> Void
                let options: AnyObject? = r is UIScene ? UIScene.OpenExternalURLOptions() : NSDictionary()
                unsafeBitCast(imp, to: Open.self)(r, selector, url as NSURL, options, nil)
                return
            }
            responder = r.next
        }
    }
}

private final class ClickableInputView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}
