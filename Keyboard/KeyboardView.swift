import SwiftUI
import UIKit

/// The keyboard in one of two layouts (Settings in the app): Voice Only, one big tap-to-speak button; or Full,
/// a typing keyboard laid out like Apple's with a mic key beside the space bar. Dictation never translates here.
struct KeyboardView: View {
    @ObservedObject var model: KeyboardModel
    static var voiceHeight: CGFloat { 150 * scale }
    static var fullHeight: CGFloat { FullKeyboard.height }
    /// 1 in portrait; 0.88 in landscape (the keyboard 12% smaller there). Set by the controller on layout.
    static var scale: CGFloat = 1
    static var landscape: Bool { scale < 1 }

    var body: some View {
        Group {
            switch model.layout {
            case .voice: VoiceKeyboard(model: model)
            case .full: FullKeyboard(model: model)
            }
        }
        .ignoresSafeArea()  // see KeyboardViewController: the box, not whatever insets iOS reports this time
        // Keys end exactly at the view's bottom. The system keyboard's bottom row reaches 4 pt lower, but iOS
        // clips a keyboard extension's window there from outside the process (unclipping our views and
        // offsetting was tried: the row is cut at the same line), so this is as low as an extension can draw.
    }
}

/// Status line text for both layouts.
private func statusText(_ model: KeyboardModel) -> String {
    switch model.phase {
    case .noAccess: "Turn on Allow Full Access in Settings › Hovir".localized
    case .off:
        // in-keyboard mic failed: say why (experimental path), then the app fallback
        if case .failed(let why) = model.webState { String(format: "%@ · tap to use the app".localized, why) } else { "Tap to start Hovir".localized }
    case .ready: model.webState == .loading && !model.shared.alive ? "Getting ready…".localized : model.shared.error ?? "Tap and speak".localized
    case .listening: model.partial.isEmpty ? "Listening…".localized : model.partial
    case .finishing: "…"
    }
}

// MARK: - voice only

/// One big mic, the live words under it; a globe only where the system bar doesn't have one.
private struct VoiceKeyboard: View {
    @ObservedObject var model: KeyboardModel

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 16) {
                LiveWaveform(levels: model.levels, bars: 14, tint: .live)
                    .scaleEffect(x: -1)
                    .frame(width: 84, height: 26)
                    .opacity(model.listening ? 1 : 0)
                MicOrb(listening: model.listening, busy: model.finishing, level: model.level, size: OrbSize.keyboard,
                       action: model.micTapped)
                    .disabled(!model.hasFullAccess)
                LiveWaveform(levels: model.levels, bars: 14, tint: .live)
                    .frame(width: 84, height: 26)
                    .opacity(model.listening ? 1 : 0)
            }
            .opacity(model.hasFullAccess ? 1 : 0.4)
            .animation(.smooth, value: model.listening)

            StatusLine(model: model)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottomLeading) {
            if model.needsGlobe {
                Button(action: model.nextKeyboard) {
                    Image(systemName: "globe")
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Next keyboard")
                .padding(6)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            DeleteKey(width: 52, height: 40, capsule: true, action: model.backspace)
                .padding(10)
        }
    }
}

private struct StatusLine: View {
    @ObservedObject var model: KeyboardModel

    var body: some View {
        let text = statusText(model)
        Text(text)
            .font(.system(size: 15, weight: model.listening ? .medium : .regular))
            .foregroundStyle(model.listening ? .primary : .secondary)
            .lineLimit(1)
            .truncationMode(.head)  // newest words stay visible
            .padding(.horizontal, 16)
            .contentTransition(.opacity)
            .animation(.smooth(duration: 0.15), value: text)
    }
}

// MARK: - full keyboard

/// One key of the full keyboard.
private enum Key: Hashable {
    case char(String), shift, delete, page, symbols, lang, mic, space, ret, globe
    /// a slot of the suggestion strip (0 left ... 2 right)
    case suggestion(Int)
}

/// Apple-style typing keyboard (English or Ukrainian letters, numbers, symbols) plus a mic key.
/// Keys are drawn by SwiftUI but touched through one multi-touch layer (KeyTouchLayer): every point belongs to
/// the nearest key (no dead gaps), a key fires the moment a finger lands, and fast overlapping taps all count.
private struct FullKeyboard: View {
    @ObservedObject var model: KeyboardModel
    @AppStorage("typingLang") private var typingLang = "en"
    @State private var page: Page = .letters
    @State private var shift = false
    @State private var capsLock = false
    @State private var lastShiftTap = Date.distantPast
    @State private var pressed: Set<Key> = []
    @State private var repeatTimer: Timer?
    @State private var pressedAt: [Key: CFTimeInterval] = [:]
    /// shortest time a key looks pressed
    private static let minShown: CFTimeInterval = 0.12
    /// press feedback appears and goes at once: no fades (they read as a glitchy half-transparent key)
    private static var instant: Transaction { var t = Transaction(); t.disablesAnimations = true; return t }
    @State private var altTimer: Timer?
    @State private var pageTimer: Timer?
    @State private var pageHeld = false
    /// when the current dictation started (for the space bar's timer)
    @State private var listeningSince: Date?
    /// keys whose long press has fired: their callout shows the alternate letter that was typed
    @State private var altFired: Set<Key> = []

    /// Hold a key for its alternate letter, as on Apple's Ukrainian keyboard.
    private static let alternates: [String: String] = ["і": "ї", "г": "ґ"]

    enum Page { case letters, numbers, symbols, emoji }

    /// Measured against the system keyboard (iPhone 16 Pro, iOS 26): its rows span 598–803 pt with 43 pt keys,
    /// but an extension's view ends at 799 pt (the system clips below it). 42 pt keys with 11 pt gaps fill
    /// 598–799: same top row, same spacing, as low as an extension can draw.
    /// Landscape, measured against the system keyboard on the phone: 31.6 pt keys, 8.4 pt gaps (iOS caps the
    /// keyboard's height there, ~201 pt; taller keys squeezed the suggestion strip).
    static var keyHeight: CGFloat { KeyboardView.landscape ? 31.6 : 43 }
    static var rowGap: CGFloat { KeyboardView.landscape ? 8.4 : 11 }
    static let keyRadius: CGFloat = 8.5
    static let sideMargin: CGFloat = 6
    /// The whole keyboard's height (the controller sizes the view to this, so nothing floats above the bottom).
    /// The suggestion strip, which is also the room above the top row for its key callouts (iOS clips anything
    /// drawn outside an extension's box). Sized so the keyboard is as tall as the system one (257 pt) on its
    /// own: shown first, it looks the same as after switching from the system keyboard (iOS keeps the taller
    /// keyboard area when the previous keyboard was taller; at 242 pt we looked cut off when shown first).
    static var calloutSpace: CGFloat { KeyboardView.landscape ? 41 : 44 }
    static var height: CGFloat { calloutSpace + 4 * keyHeight + 3 * rowGap + 8 }

    private var letterRows: [[String]] {
        typingLang == "uk"
            ? [["й", "ц", "у", "к", "е", "н", "г", "ш", "щ", "з", "х"],  // ї, ґ: hold і, г (as Apple's)
               ["ф", "і", "в", "а", "п", "р", "о", "л", "д", "ж", "є"],
               ["я", "ч", "с", "м", "и", "т", "ь", "б", "ю"]]
            : [["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
               ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
               ["z", "x", "c", "v", "b", "n", "m"]]
    }

    private var rows: [[String]] {
        switch page {
        case .letters: letterRows
        case .numbers: [["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
                        ["-", "/", ":", ";", "(", ")", typingLang == "uk" ? "₴" : "$", "&", "@", "\""],
                        [".", ",", "?", "!", "'"]]
        case .symbols: [["[", "]", "{", "}", "#", "%", "^", "*", "+", "="],
                        ["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"],
                        [".", ",", "?", "!", "'"]]
        case .emoji: letterRows  // not shown (EmojiPage covers the keys)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                let gap: CGFloat = 6
                // the grid of the page showing: number/symbol pages are 10 wide in every language (Apple's
                // Ukrainian letters are 11 wide, which made its number keys narrow and inset)
                let columns = CGFloat(page == .letters ? max(10, letterRows[0].count) : 10)
                let keyW = (geo.size.width - 2 * Self.sideMargin - gap * (columns - 1)) / columns
                VStack(spacing: Self.rowGap) {
                    if page == .emoji {
                        // hold 123: the emoji page in place of the keys
                        EmojiPage(model: model) { page = .letters; refreshShift() }
                            .frame(height: 4 * Self.keyHeight + 3 * Self.rowGap + Self.calloutSpace - model.topCompensation)
                    } else {
                    charRow(rows[0], keyW: keyW, gap: gap, top: true)
                        .zIndex(rowPressed(rows[0]) ? 1 : 0)
                    charRow(rows[1], keyW: keyW, gap: gap)
                        .zIndex(rowPressed(rows[1]) ? 1 : 0)
                    // Apple: English shift/delete are wider with a gap; Ukrainian's 9 letters leave them letter-wide
                    let narrowFn = page == .letters && rows[2].count >= 9
                    let fnW = narrowFn ? keyW : keyW * 1.36
                    HStack(spacing: gap) {
                        if page == .letters {
                            key(.shift, width: fnW, function: !(shift || capsLock)) {
                                Image(systemName: capsLock ? "capslock.fill" : shift ? "shift.fill" : "shift")
                            }
                        } else {
                            key(.symbols, width: fnW) {
                                Text(page == .numbers ? "#+=" : "123").font(.system(size: 15))
                            }
                        }
                        // spacers only around the narrower English/number rows: each one adds a gap,
                        // and the full-width Ukrainian row has none to spare
                        if !narrowFn { Spacer(minLength: 0) }
                        HStack(spacing: gap) {
                            ForEach(rows[2], id: \.self) { c in
                                // Apple's number/symbol pages: five wide punctuation keys (~49 pt on a 402 pt screen)
                                charKey(c, width: page == .letters ? keyW : keyW * 1.48)
                            }
                        }
                        if !narrowFn { Spacer(minLength: 0) }
                        key(.delete, width: fnW) {
                            Image(systemName: pressed.contains(.delete) ? "delete.left.fill" : "delete.left")
                        }
                    }
                    .zIndex(rowPressed(rows[2]) ? 1 : 0)
                    bottomRow(keyW: keyW, gap: gap)
                    }
                }
                .padding(.horizontal, Self.sideMargin)
                .padding(.top, 3)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            // touches come from the controller's UIKit surface (multi-touch outside SwiftUI): hand it the keys
            .background(alignment: .top) {
                // behind the rows, so key callouts cover it (as on the system keyboard)
                if page != .emoji { suggestionBar }
            }
            .onPreferenceChange(KeyFrames.self) { f in
                var keys: [AnyHashable: CGRect] = [:], strip: [AnyHashable: CGRect] = [:]
                for (k, r) in f {
                    if case .suggestion = k { strip[AnyHashable(k)] = r } else { keys[AnyHashable(k)] = r }
                }
                model.touch.frames = keys
                model.touch.stripFrames = strip
            }
        }
        .onAppear {
            connectTouches()
            refreshShift()
            #if DEBUG
            // App Group "debug-pressed" (e.g. "q,f"): show those keys held, for simulator screenshots
            if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Bridge.appGroup),
               let keys = try? String(contentsOf: dir.appendingPathComponent("debug-pressed"), encoding: .utf8) {
                pressed = Set(keys.split(separator: ",").map { Key.char(String($0).trimmingCharacters(in: .whitespacesAndNewlines)) })
            }
            // "debug-page": numbers|symbols, "debug-lang": uk|en
            if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Bridge.appGroup) {
                if let p = try? String(contentsOf: dir.appendingPathComponent("debug-page"), encoding: .utf8) {
                    page = p.hasPrefix("sym") ? .symbols : p.hasPrefix("num") ? .numbers : p.hasPrefix("emo") ? .emoji : .letters
                }
                if let l = try? String(contentsOf: dir.appendingPathComponent("debug-lang"), encoding: .utf8) {
                    typingLang = l.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            #endif
        }
        .onChange(of: model.contextTick) { connectTouches(); refreshShift() }  // also on reappearing
        .onChange(of: model.listening, initial: true) { listeningSince = model.listening ? Date() : nil }
        .onChange(of: page) {
            connectTouches()
            // the emoji grid scrolls: plain SwiftUI touches there, the key surface steps aside
            model.touch.isHidden = page == .emoji
        }
        .onChange(of: shift) { connectTouches() }
        .onChange(of: capsLock) { connectTouches() }
        .onChange(of: typingLang) { connectTouches() }
        .onChange(of: page) { pressed = [] }
    }

    /// top: no room above the keyboard for a bubble (iOS clips it), so the key enlarges in place
    private func charRow(_ keys: [String], keyW: CGFloat, gap: CGFloat, top: Bool = false) -> some View {
        HStack(spacing: gap) {
            ForEach(keys, id: \.self) { c in charKey(c, width: keyW, topRow: top) }
        }
        .frame(maxWidth: .infinity)
    }

    /// Apple's suggestion bar (letters), measured on the phone: three equal slots across the full width, two
    /// dividers 23.7 pt long centred 24.7 pt below the keyboard's top edge, faint. The correction (what space
    /// will do) in the middle slot.
    private var suggestionBar: some View {
        let items = model.suggestions
        return HStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { i in
                let item = i < items.count ? items[i] : nil
                ZStack {
                    if pressed.contains(.suggestion(i)) && item != nil {
                        RoundedRectangle(cornerRadius: 8).fill(Color.keyGlass).padding(.horizontal, 4)
                    }
                    if let item {
                        Text(item.kind == .verbatim && items.contains { $0.kind == .correction } ? "\u{201C}\(item.text)\u{201D}" : item.text)
                            .font(.system(size: 17, weight: item.kind == .correction ? .semibold : .regular))
                            .foregroundStyle(item.kind == .correction ? Color.primary : Color.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .padding(.horizontal, 6)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(GeometryReader { g in
                    Color.clear.preference(key: KeyFrames.self, value: [Key.suggestion(i): g.frame(in: .global)])
                })
                .overlay(alignment: .trailing) {
                    if i < 2 { Rectangle().fill(Color.stripDivider).frame(width: 1, height: 23.7).offset(x: 0.5) }
                }
            }
        }
        // centred 24.7 pt below the keyboard's top edge; when iOS adds space above us, that edge is higher
        .offset(y: 24.7 - 22 - model.topCompensation)
        .frame(height: 44, alignment: .top)
        .accessibilityElement(children: .contain)
    }

    private func rowPressed(_ keys: [String]) -> Bool {
        keys.contains { pressed.contains(.char($0)) }
    }

    private func bottomRow(keyW: CGFloat, gap: CGFloat) -> some View {
        HStack(spacing: gap) {
            key(.page, width: 43) {
                Text(page == .letters ? "123" : typingLang == "uk" ? "АБВ" : "ABC").font(.system(size: 15))
            }
            if model.needsGlobe {
                key(.globe, width: 43) { Image(systemName: "globe") }
            }
            key(.lang, width: 43) {
                Text(typingLang == "uk" ? "UA" : "EN").font(.system(size: 14, weight: .semibold))
            }
            key(.mic, width: 43, fill: model.listening ? .live : pressed.contains(.mic) ? .micPressed : .mic) {
                Image(systemName: model.listening ? "stop.fill" : model.finishing ? "ellipsis" : "mic.fill")
                    .foregroundStyle(Color.white)
            }
            key(.space, width: nil, function: false) {
                if model.listening {
                    RecordingBar(model: model, startedAt: listeningSince ?? Date())
                } else {
                    Text(typingLang == "uk" ? "пробіл" : "space").font(.system(size: 16)).foregroundStyle(.secondary)
                }
            }
            key(.ret, width: 93) {
                if model.returnLabel == "return" {
                    Image(systemName: "return.left").font(.system(size: 20))
                } else {
                    Text(model.returnLabel).font(.system(size: 16))
                }
            }
        }
    }

    private func display(_ c: String) -> String {
        if c == "\"" { return "”" }  // labels as on the system keyboard (what's typed: KeyboardModel.smartQuote)
        if c == "'" { return "’" }
        return page == .letters && (shift || capsLock) ? c.uppercased() : c
    }

    private func charKey(_ c: String, width: CGFloat, callout: Bool = true, topRow: Bool = false) -> some View {
        key(.char(c), width: width, function: false, callout: callout, topRow: topRow) {
            Text(display(c)).font(.system(size: KeyboardView.landscape ? 21 : 25))
        }
    }

    /// A key face; touches come from KeyTouchLayer, VoiceOver activates it directly.
    private func key<L: View>(_ k: Key, width: CGFloat?, function: Bool = true, fill: Color? = nil,
                              callout showsCallout: Bool = true, topRow: Bool = false,
                              @ViewBuilder label: () -> L) -> some View {
        // iOS 26 keyboard: every key the same translucent face over the system's glass, round corners, no shadow
        let isDown = pressed.contains(k)
        let isChar: Bool = { if case .char = k { return true }; return false }()
        let callout: String? = {
            guard isDown && showsCallout, case .char(let c) = k else { return nil }
            // after a long press: the alternate it typed
            if altFired.contains(k), let alt = Self.alternates[c] { return display(c) != c ? alt.uppercased() : alt }
            return display(c)
        }()
        // what a long press on this key would type, shown small in the bubble's corner while it's held
        let calloutHint: String? = {
            guard callout != nil, !altFired.contains(k), page == .letters, case .char(let c) = k,
                  let alt = Self.alternates[c] else { return nil }
            return display(c) != c ? alt.uppercased() : alt
        }()
        return label()
            .font(.system(size: 19, weight: .regular))
            .foregroundStyle(.primary)
            .frame(maxWidth: width ?? .infinity)
            .frame(width: width, height: Self.keyHeight)
            // characters: Apple's callout (the key grows a bubble above it with the character); other keys
            // brighten while held
            .background(isDown && isChar ? Color.calloutFace : fill ?? (isDown ? Color.keyPressed : Color.keyGlass),
                        in: .rect(cornerRadius: Self.keyRadius))
            .overlay(alignment: .bottom) {
                if let callout {
                    // full-size bubble, except on the top row: only the room above it inside the keyboard
                    KeyCallout(text: callout, hint: calloutHint, keyHeight: Self.keyHeight,
                               maxBubble: topRow ? Self.calloutSpace - model.topCompensation + 8 : .infinity)
                }
            }
            .overlay {
                // top row: the pressed key grows a little sideways, bright, with a big character
                if isDown && !showsCallout, case .char(let c) = k {
                    Text(display(c))
                        .font(.system(size: 32))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.calloutFace, in: .rect(cornerRadius: Self.keyRadius))
                        .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                        .padding(.horizontal, -6)
                        .allowsHitTesting(false)
                }
            }
            .zIndex(isDown && isChar ? 1 : 0)
            .background(GeometryReader { g in
                Color.clear.preference(key: KeyFrames.self, value: [k: g.frame(in: .global)])
            })
            .accessibilityElement()
            .accessibilityLabel(accessibilityName(k))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { down(k); up(k) }
    }

    private func accessibilityName(_ k: Key) -> String {
        if case .char = k { return rawAccessibilityName(k) }
        if case .suggestion = k { return rawAccessibilityName(k) }
        return rawAccessibilityName(k).localized
    }

    private func rawAccessibilityName(_ k: Key) -> String {
        switch k {
        case .char(let c): display(c)
        case .shift: "Shift"
        case .delete: "Delete"
        case .page: page == .letters ? "Numbers" : "Letters"
        case .symbols: page == .numbers ? "Symbols" : "Numbers"
        case .lang: typingLang == "uk" ? "Ukrainian, switch to English" : "English, switch to Ukrainian"
        case .mic: model.listening ? "Stop dictation" : "Dictate"
        case .space: model.listening ? "Stop dictation" : "Space"
        case .ret: model.returnLabel
        case .globe: "Next keyboard"
        case .suggestion(let i): i < model.suggestions.count ? model.suggestions[i].text : ""
        }
    }

    // MARK: touches

    private func connectTouches() {
        model.typingLang = typingLang
        model.touch.down = { k in if let k = k.base as? Key { down(k) } }
        model.touch.up = { k in if let k = k.base as? Key { up(k) } }
        model.touch.isLetter = { k in
            guard let key = k.base as? Key, case .char(let c) = key else { return false }
            return c.first?.isLetter == true
        }
        model.touch.prior = { k in
            guard page == .letters, let key = k.base as? Key, case .char(let c) = key else { return 1 }
            return model.letterPrior(c, lang: typingLang)
        }
    }

    /// Automatic capital at a sentence start (never over caps lock).
    private func refreshShift() {
        model.updateSuggestions()  // same moments: after every key and whenever the text changes
        guard !capsLock, page == .letters else { return }
        shift = model.wantsCapital
    }

    /// A finger landed on k: act now (no waiting for the finger to lift, so rolled-over taps aren't lost).
    private func down(_ k: Key) {
        pressedAt[k] = CACurrentMediaTime()
        withTransaction(Self.instant) { _ = pressed.insert(k) }
        switch k {
        case .char(let c):
            model.type(c == "\"" || c == "'" ? c : display(c))  // quotes: the model picks “ ” ‘ ’ by context
            if page == .letters, let alt = Self.alternates[c] {
                let typedUpper = display(c) != c
                altTimer?.invalidate()
                altTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { _ in
                    guard pressed.contains(k) else { return }
                    model.backspace()  // the held letter becomes its alternate
                    model.type(typedUpper ? alt.uppercased() : alt)
                    withTransaction(Self.instant) { _ = altFired.insert(k) }
                }
            }
            if page == .letters {
                if shift && !capsLock { shift = false }  // one-shot shift
            } else if c == "'" {
                page = .letters  // like iOS: an apostrophe goes back to letters
            }
            refreshShift()
        case .space where model.listening:
            // while dictating, the space bar shows the recording: tapping it stops, like the mic key
            model.micTapped()
        case .space:
            model.space()
            if page != .letters { page = .letters }  // like iOS: space after a number goes back to letters
            refreshShift()
        case .delete:
            model.click()
            model.deleteKey()  // undoes an autocorrection, else deletes
            refreshShift()
            repeatTimer?.invalidate()
            // 0.45 s before repeating, then ~12 deletes a second
            repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { _ in
                repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in model.backspace() }
            }
        case .shift:
            model.click()
            let now = Date()
            if capsLock { capsLock = false; shift = false }
            else if now.timeIntervalSince(lastShiftTap) < 0.35 { capsLock = true; shift = true }  // double tap
            else { shift.toggle() }
            lastShiftTap = now
        case .page:
            // tap (on release): letters <-> numbers; hold: the emoji page
            model.click()
            pageHeld = false
            pageTimer?.invalidate()
            pageTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { _ in
                guard pressed.contains(.page) else { return }
                pageHeld = true
                model.click()
                page = .emoji
            }
        case .symbols:
            model.click()
            page = page == .numbers ? .symbols : .numbers
        case .lang:
            model.click()
            typingLang = typingLang == "uk" ? "en" : "uk"
            page = .letters
        case .mic:
            model.micTapped()  // plays the begin/end dictation tone itself (no key click on top)
        case .ret:
            model.newline()
            refreshShift()
        case .globe:
            model.nextKeyboard()
        case .suggestion(let i):
            if i < model.suggestions.count { model.apply(model.suggestions[i]) }
        }
    }

    private func up(_ k: Key) {
        // a fast tap lasts ~50 ms: one or two frames, so the callout only flickered. Like the system keyboard,
        // keep it up at least `minShown`; a new press of the same key in the meantime keeps it.
        let downAt = pressedAt[k] ?? 0
        let wait = max(0, Self.minShown - (CACurrentMediaTime() - downAt))
        if wait == 0 { withTransaction(Self.instant) { _ = pressed.remove(k); _ = altFired.remove(k) } }
        else {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
                guard pressedAt[k] == downAt else { return }  // pressed again: that press owns it
                withTransaction(Self.instant) { _ = pressed.remove(k); _ = altFired.remove(k) }
            }
        }
        if k == .delete { repeatTimer?.invalidate(); repeatTimer = nil }
        if k == .page {
            pageTimer?.invalidate(); pageTimer = nil
            if !pageHeld {
                page = page == .letters ? .numbers : .letters
                refreshShift()
            }
        }
        if case .char = k { altTimer?.invalidate(); altTimer = nil }
    }
}

/// Emoji, opened by holding 123 (a keyboard extension can't bring up the system emoji keyboard). One
/// category at a time, recents first; ABC back, category tabs, delete along the bottom.
private struct EmojiPage: View {
    @ObservedObject var model: KeyboardModel
    let onABC: () -> Void
    @AppStorage("recentEmoji") private var recentRaw = ""
    /// the category showing: -1 recents, else an index into `categories` (one at a time: buttons always work,
    /// and only one category's emoji are ever on screen)
    @State private var selected: Int?

    static let categories: [(icon: String, name: String, emoji: String)] = [
        ("face.smiling", "Smileys", "😀😃😄😁😆😅😂🤣🥲😊😇🙂🙃😉😌😍🥰😘😗😙😚😋😛😝😜🤪🤨🧐🤓😎🥸🤩🥳😏😒😞😔😟😕🙁😣😖😫😩🥺😢😭😤😠😡🤬🤯😳🥵🥶😱😨😰😥😓🫣🤗🫡🤔🫢🤭🤫🤥😶😐😑😬🫠🙄😯😦😧😮😲🥱😴🤤😪😵🫥🤐🥴🤢🤮🤧😷🤒🤕🤑🤠😈👿👹👺🤡💩👻💀👽🤖🎃😺😸😹😻😼😽🙀😿😾"),
        ("hand.raised", "People", "👋🤚🖐✋🖖👌🤌🤏✌🤞🫰🤟🤘🤙👈👉👆🖕👇☝🫵👍👎✊👊🤛🤜👏🙌🫶👐🤲🤝🙏✍💅🤳💪🦾🦵🦶👂🦻👃🧠🫀🫁🦷🦴👀👁👅👄🫦👶🧒👦👧🧑👱👨🧔👩🧓👴👵🙍🙎🙅🙆💁🙋🧏🙇🤦🤷👮💂🥷👷🤴👸👳👲🧕🤵👰🤰🤱👼🎅🤶🦸🦹🧙🧚🧛🧜🧝🧞🧟💆💇🚶🧍🧎🏃💃🕺👯🧖🧗🤺🏇🏂🏄🚣🏊🚴🚵🤸🤼🤽🤾🤹🧘🛀🛌👭👫👬💏💑👪"),
        ("pawprint", "Animals & Nature", "🐶🐱🐭🐹🐰🦊🐻🐼🐨🐯🦁🐮🐷🐸🐵🙈🙉🙊🐒🐔🐧🐦🐤🐣🐥🦆🦅🦉🦇🐺🐗🐴🦄🐝🪱🐛🦋🐌🐞🐜🪰🪲🪳🦟🦗🦂🐢🐍🦎🦖🦕🐙🦑🦐🦞🦀🐡🐠🐟🐬🐳🐋🦈🐊🐅🐆🦓🦍🦧🐘🦛🦏🐪🐫🦒🦘🦬🐃🐂🐄🐎🐖🐏🐑🦙🐐🦌🐕🐩🦮🐈🐓🦃🦤🦚🦜🦢🦩🐇🦝🦨🦡🦫🦦🦥🐁🐀🦔🌵🎄🌲🌳🌴🪵🌱🌿🍀🎍🪴🎋🍃🍂🍁🍄🐚🪨🌾💐🌷🌹🥀🌺🌸🌼🌻🌞🌝🌛🌜🌚🌕🌖🌗🌘🌑🌒🌓🌔🌙🌎🌍🌏🪐💫🌟✨💥🔥🌈🌤🌥🌦🌧🌩🌨🌬💨💧💦🫧🌊🌫"),
        ("fork.knife", "Food & Drink", "🍏🍎🍐🍊🍋🍌🍉🍇🍓🫐🍈🍒🍑🥭🍍🥥🥝🍅🍆🥑🥦🥬🥒🫑🌽🥕🫒🧄🧅🥔🍠🥐🥯🍞🥖🥨🧀🥚🍳🧈🥞🧇🥓🥩🍗🍖🌭🍔🍟🍕🫓🥪🥙🧆🌮🌯🫔🥗🥘🫕🥫🍝🍜🍲🍛🍣🍱🥟🦪🍤🍙🍚🍘🍥🥠🥮🍢🍡🍧🍨🍦🥧🧁🍰🎂🍮🍭🍬🍫🍿🍩🍪🌰🥜🍯🥛🍼🫖🍵🧃🥤🧋🍶🍺🍻🥂🍷🥃🍸🍹🧉🍾🧊🥄🍴🍽🥣🥡🥢🧂"),
        ("soccerball", "Activity", "🏀🏈🥎🎾🏐🏉🥏🎱🪀🏓🏸🏒🏑🥍🏏🪃🥅🪁🏹🎣🤿🥊🥋🎽🛹🛼🛷🥌🎿🪂🏆🥇🥈🥉🏅🎖🏵🎗🎫🎟🎪🎭🩰🎨🎬🎤🎧🎼🎹🥁🪘🎷🎺🪗🎸🪕🎻🎲🎯🎳🎮🎰🧩"),
        ("car", "Travel & Places", "🚗🚕🚙🚌🚎🏎🚓🚑🚒🚐🛻🚚🚛🚜🛴🚲🛵🏍🛺🚨🚔🚍🚘🚖🚡🚠🚟🚃🚋🚞🚝🚄🚅🚈🚂🚆🚇🚊🚉🛫🛬🛩💺🛰🚀🛸🚁🛶🚤🛥🛳🚢🪝🚧🚦🚥🚏🗺🗿🗽🗼🏰🏯🏟🎡🎢🎠🏖🏝🏜🌋🏔🗻🏕🛖🏠🏡🏘🏚🏗🏭🏢🏬🏣🏤🏥🏦🏨🏪🏫🏩💒🏛🕌🕍🛕🕋🛤🛣🗾🎑🏞🌅🌄🌠🎇🎆🌇🌆🏙🌃🌌🌉🌁"),
        ("lightbulb", "Objects", "📱📲💻🖥🖨🖱🖲🕹🗜💽💾💿📀📼📷📸📹🎥📽🎞📞📟📠📺📻🎙🎚🎛🧭⏱⏲⏰🕰⏳📡🔋🔌💡🔦🕯🪔🧯🛢💸💵💴💶💷🪙💰💳💎🪜🧰🪛🔧🔨🛠🪚🔩🪤🧱🧲🔫💣🧨🪓🔪🗡🛡🚬🪦🏺🔮📿🧿💈🔭🔬🕳🩹🩺💊💉🩸🧬🦠🧫🧪🌡🧹🪠🧺🧻🚽🚰🚿🛁🧼🪥🪒🧽🪣🧴🛎🔑🗝🚪🪑🛋🛏🧸🪆🖼🪞🪟🛍🛒🎁🎈🎏🎀🪄🪅🎊🎉🎎🏮🎐🧧📩📨📧💌📥📤📦🏷🪧📪📫📬📭📮📯📜📃📄📑🧾📊📈📉🗒🗓📆📅🗑📇🗃🗳🗄📋📁📂🗂🗞📰📓📔📒📕📗📘📙📚📖🔖🧷🔗📎🖇📐📏🧮📌📍🖊🖋🖌🖍📝🔍🔎🔏🔐🔒🔓"),
        ("heart", "Symbols", "🧡💛💚💙💜🖤🤍🤎💔💕💞💓💗💖💘💝💟🕉🔯🕎🛐⛎🆔🉑📴📳🈶🈸🈺🆚💮🉐🈴🈵🈹🈲🆎🆑🆘❌⭕🛑⛔📛🚫💯💢🚷🚯🚳🚱🔞📵🚭❗❕❓❔🔅🔆🚸🔱🔰✅💹❎🌐💠🌀💤🏧🚾🛗🈳🛂🛃🛄🛅🚹🚺🚼🚻🚮🎦📶🈁🔣🔤🔡🔠🆖🆗🆙🆒🆕🆓🔟🔢⏸⏯⏹⏺⏭⏮⏩⏪⏫⏬🔼🔽🔀🔁🔂🔄🔃🎵🎶➕➖➗🟰💲💱➰➿🔚🔙🔛🔝🔜🔘🔴🟠🟡🟢🔵🟣🟤🔺🔻🔸🔹🔶🔷🔳🔲🟥🟧🟨🟩🟦🟪🟫🔈🔇🔉🔊🔔🔕📣📢💬💭🗯🃏🎴🕐🕑🕒🕓🕔🕕🕖🕗🕘🕙🕚🕛"),
    ]

    private var recents: [String] { recentRaw.isEmpty ? [] : recentRaw.components(separatedBy: " ") }

    private var current: Int { selected ?? (recents.isEmpty ? 0 : -1) }

    private var tabs: [(id: Int, icon: String, name: String)] {
        (recents.isEmpty ? [] : [(-1, "clock", "Recently Used")]) + Self.categories.enumerated().map { ($0.offset, $0.element.icon, $0.element.name) }
    }

    private var items: [String] {
        current == -1 ? recents : Self.categories[current].emoji.map(String.init)
    }

    var body: some View {
        VStack(spacing: 4) {
            Text(tabs.first { $0.id == current }?.name.localized.uppercased() ?? "")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.top, 6)
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 8), spacing: 4) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, e in
                        Button { tapped(e) } label: {
                            Text(e).font(.system(size: 30)).frame(maxWidth: .infinity, minHeight: 38)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .id(current)  // a new category starts at its top
            }
            .noScrollEdgeBlur()  // iOS 26 blurs content under the top edge: here it looked like a glitch
            HStack(spacing: 4) {
                Button(action: { UIDevice.current.playInputClick(); onABC() }) {
                    Text(model.typingLang == "uk" ? "АБВ" : "ABC")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(width: 46, height: 32)
                        .background(Color.keyGlass, in: .rect(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                ForEach(tabs, id: \.id) { tab in
                    Button {
                        UIDevice.current.playInputClick()
                        selected = tab.id
                    } label: {
                        Image(systemName: tab.icon)
                            .font(.system(size: 15))
                            .foregroundStyle(tab.id == current ? Color.primary : Color.secondary)
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .background(tab.id == current ? Color.keyGlass : .clear, in: .rect(cornerRadius: 8))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tab.name.localized)
                    .accessibilityAddTraits(tab.id == current ? .isSelected : [])
                }
                DeleteKey(width: 46, height: 32, action: model.backspace)
            }
        }
    }

    private func tapped(_ e: String) {
        model.type(e)
        var r = recents.filter { $0 != e }
        r.insert(e, at: 0)
        recentRaw = r.prefix(32).joined(separator: " ")
    }
}

/// The space bar while dictating: live waveform and elapsed time, side by side (the words themselves go
/// straight into the text, so they aren't repeated here).
private struct RecordingBar: View {
    @ObservedObject var model: KeyboardModel
    let startedAt: Date

    var body: some View {
        HStack(spacing: 10) {
            LiveWaveform(levels: model.levels, bars: 14, tint: .live)
                .frame(width: 64, height: 18)
                .clipped()
            TimelineView(.periodic(from: startedAt, by: 1)) { ctx in
                let t = Int(ctx.date.timeIntervalSince(startedAt))
                Text(String(format: "%d:%02d", t / 60, t % 60))
                    .font(.system(size: 15, weight: .medium).monospacedDigit())
                    .foregroundStyle(.primary)
                    .frame(width: 40, alignment: .leading)
            }
        }
        .accessibilityLabel("Recording, tap to stop")
    }
}

private extension View {
    @ViewBuilder func noScrollEdgeBlur() -> some View {
        if #available(iOS 26, *) { self.scrollEdgeEffectHidden(true, for: .all) } else { self }
    }
}

private struct KeyFrames: PreferenceKey {
    static var defaultValue: [Key: CGRect] = [:]
    static func reduce(value: inout [Key: CGRect], nextValue: () -> [Key: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Apple's key callout: a taller, wider bubble rising from the pressed key, showing the character large.
/// Drawn over the key (the key's own face is the bubble's foot), so it reads as one shape.
private struct KeyCallout: View {
    let text: String
    /// the key's long-press letter, small in the bubble's top-right corner (nil: none, or already typed)
    var hint: String? = nil
    let keyHeight: CGFloat
    /// the tallest the bubble may be (top row: the room above it inside the keyboard)
    var maxBubble: CGFloat = .infinity

    var body: some View {
        GeometryReader { g in
            // as tall as fits above the top row inside the keyboard (strip + the 8 pt margin above the rows)
            let w = g.size.width, bubbleW = w + 32
            let bubbleH = min(keyHeight * 1.4, maxBubble)
            // edge keys: slide the bubble inward so it stays on screen (as the system keyboard does)
            let keyMinX = g.frame(in: .global).minX
            let screenW = g.frame(in: .global).maxX + (UIScreen.main.bounds.width - g.frame(in: .global).maxX)
            let margin: CGFloat = 2
            let overLeft = max(0, margin - (keyMinX - (bubbleW - w) / 2))
            let overRight = max(0, (keyMinX + w + (bubbleW - w) / 2) - (screenW - margin))
            let shift = overLeft - overRight
            ZStack(alignment: .top) {
                CalloutShape(keyWidth: w, keyLeft: (bubbleW - w) / 2 - shift, bubbleWidth: bubbleW,
                             bubbleHeight: bubbleH, keyHeight: keyHeight)
                    .fill(Color.calloutFace)
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                Text(text)
                    .font(.system(size: min(42, bubbleH * 0.8)))
                    .foregroundStyle(.primary)
                    .frame(width: bubbleW, height: bubbleH)
                    .overlay(alignment: .topTrailing) {
                        if let hint {
                            Text(hint)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.top, 3)
                                .padding(.trailing, 6)
                        }
                    }
            }
            .frame(width: bubbleW, height: bubbleH + keyHeight)
            .position(x: w / 2 + shift, y: g.size.height - (bubbleH + keyHeight) / 2)
        }
        .allowsHitTesting(false)
    }
}

/// Bubble on top, narrowing into the key below (the iPhone callout silhouette). keyLeft: where the key sits
/// under the bubble (centred, or off-centre for edge keys whose bubble slid inward).
private struct CalloutShape: Shape {
    let keyWidth: CGFloat, keyLeft: CGFloat, bubbleWidth: CGFloat, bubbleHeight: CGFloat, keyHeight: CGFloat

    func path(in rect: CGRect) -> Path {
        let r: CGFloat = 10, kr: CGFloat = 8.5
        let kl = keyLeft, kR = keyLeft + keyWidth, bh = bubbleHeight, bottom = bubbleHeight + keyHeight
        var p = Path()
        p.addRoundedRect(in: CGRect(x: 0, y: 0, width: bubbleWidth, height: bh), cornerSize: CGSize(width: r, height: r))
        // neck + key
        var k = Path()
        k.move(to: CGPoint(x: min(kl, 0), y: bh - r))
        k.addCurve(to: CGPoint(x: kl, y: bh + 10), control1: CGPoint(x: min(kl, 0), y: bh + 2), control2: CGPoint(x: kl, y: bh + 2))
        k.addLine(to: CGPoint(x: kl, y: bottom - kr))
        k.addQuadCurve(to: CGPoint(x: kl + kr, y: bottom), control: CGPoint(x: kl, y: bottom))
        k.addLine(to: CGPoint(x: kR - kr, y: bottom))
        k.addQuadCurve(to: CGPoint(x: kR, y: bottom - kr), control: CGPoint(x: kR, y: bottom))
        k.addLine(to: CGPoint(x: kR, y: bh + 10))
        let right = max(kR, bubbleWidth)
        k.addCurve(to: CGPoint(x: right, y: bh - r), control1: CGPoint(x: kR, y: bh + 2), control2: CGPoint(x: right, y: bh + 2))
        k.closeSubpath()
        // one outline: two subpaths drawn in opposite directions cancelled where they overlapped
        return p.union(k)
    }
}

/// Backspace: one delete on touch-down, then repeats while held, like the system key.
private struct DeleteKey: View {
    var width: CGFloat = 48
    var height: CGFloat = 42
    /// capsule on the voice keyboard, key face on the full one
    var capsule = false
    var action: () -> Void
    @State private var timer: Timer?
    @State private var pressed = false

    var body: some View {
        Image(systemName: pressed ? "delete.left.fill" : "delete.left")
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(.primary)
            .frame(width: width, height: height)
            .background(pressed ? Color.keyPressed : Color.keyGlass, in: .rect(cornerRadius: capsule ? height / 2 : 8.5))
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard timer == nil else { return }
                        pressed = true
                        UIDevice.current.playInputClick()
                        action()
                        // 0.45 s before repeating, then ~12 deletes a second
                        timer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { _ in
                            timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in action() }
                        }
                    }
                    .onEnded { _ in
                        timer?.invalidate()
                        timer = nil
                        pressed = false
                    }
            )
            .accessibilityLabel("Delete")
            .accessibilityAddTraits(.isButton)
    }
}

private extension Color {
    /// iOS 26 key face: translucent white over the keyboard's glass (lighter while pressed)
    static let keyGlass = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(white: 1, alpha: 0.18) : UIColor(white: 1, alpha: 0.5) })
    static let keyPressed = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(white: 1, alpha: 0.32) : UIColor(white: 1, alpha: 0.85) })
    /// the callout bubble: opaque, like the system's
    static let calloutFace = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(white: 0.42, alpha: 1) : .white })
    /// suggestion-strip dividers: as faint as the system's (dark: 49 on a 32 background, measured)
    static let stripDivider = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(white: 1, alpha: 0.075) : UIColor(white: 0, alpha: 0.08) })
    /// the dictation key: the system blue (pressed: a shade darker), so it stands apart from the letters
    static let mic = Color(uiColor: .systemBlue)
    static let micPressed = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.00, green: 0.44, blue: 0.85, alpha: 1) : UIColor(red: 0.00, green: 0.38, blue: 0.80, alpha: 1) })
}
