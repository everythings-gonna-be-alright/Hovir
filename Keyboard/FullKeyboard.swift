import SwiftUI
import UIKit

// MARK: - full keyboard

/// One key of the full keyboard.
enum Key: Hashable {
    case char(String), shift, delete, page, symbols, lang, mic, space, ret, globe, emoji
    /// a slot of the suggestion strip (0 left ... 2 right)
    case suggestion(Int)
    /// emoji search (in the strip while searching): a result, and the ✕ that ends the search
    case searchResult(Int), searchCancel
}

/// Apple-style typing keyboard (English or Ukrainian letters, numbers, symbols) plus a mic key.
/// Keys are drawn by SwiftUI but touched through one multi-touch layer (KeyTouchLayer): every point belongs to
/// the nearest key (no dead gaps), a key fires the moment a finger lands, and fast overlapping taps all count.
struct FullKeyboard: View {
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

    /// The space bar's gesture: a tap types a space (on release), a quick sideways swipe switches the language,
    /// holding it turns the keyboard into a trackpad that moves the cursor.
    enum SpaceMode { case tap, swipe, trackpad, stopsDictation }
    @State private var spaceMode: SpaceMode = .tap
    @State private var spaceTimer: Timer?
    @State private var spaceDX: CGFloat = 0
    /// how far the trackpad has moved the cursor, in points of finger travel
    @State private var cursorX: CGFloat = 0
    private static let cursorStep: CGFloat = 9
    /// delete: repeats so far (it speeds up to whole words), and whether a swipe left already deleted a word
    @State private var deleteRepeats = 0
    @State private var deleteSwiped = false
    /// set when the mic key started dictation: holding it past `pushToTalk` stops on release
    @State private var micDownAt: CFTimeInterval?
    /// Emoji search: the letter keys type into `searchQuery` (shown in the strip with its results) instead of
    /// the text field. A keyboard can't type into a text field of its own, so the search field is drawn.
    @State private var emojiSearch = false
    @State private var searchQuery = ""
    @AppStorage("recentEmoji") private var recentEmojiRaw = ""
    private var searchResults: [String] { Array(EmojiPage.search(searchQuery, recents: recentEmojiRaw).prefix(7)) }

    /// the space bar's language labels while they slide: the outgoing one (nil when none) and the new one
    @State private var labelLang: String?
    @State private var outOffset: CGFloat = 0
    @State private var outOpacity: Double = 1
    @State private var langOffset: CGFloat = 0
    @State private var langOpacity: Double = 1
    private static let pushToTalk: CFTimeInterval = 0.5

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
                        EmojiPage(model: model, onABC: { page = .letters; refreshShift() },
                                  onSearch: { startEmojiSearch() })
                            // the whole keyboard (less the rows' 3 pt top padding): no empty band above the search field
                            .frame(height: Self.height - 3 - model.topCompensation + model.extraHeight)
                    } else {
                    charRow(rows[0], keyW: keyW, gap: gap, top: true)
                        .zIndex(rowPressed(rows[0]) ? 1 : 0)
                        .opacity(spaceMode == .trackpad ? 0.15 : 1)
                    charRow(rows[1], keyW: keyW, gap: gap)
                        .zIndex(rowPressed(rows[1]) ? 1 : 0)
                        .opacity(spaceMode == .trackpad ? 0.15 : 1)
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
                    .opacity(spaceMode == .trackpad ? 0.15 : 1)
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
                if page != .emoji { if emojiSearch { searchBar } else { suggestionBar } }
            }
            .onPreferenceChange(KeyFrames.self) { f in
                var keys: [AnyHashable: CGRect] = [:], strip: [AnyHashable: CGRect] = [:]
                for (k, r) in f {
                    // the strip's suggestions: hit only exactly, never as the nearest key
                    switch k {
                    case .suggestion, .searchResult, .searchCancel: strip[AnyHashable(k)] = r
                    default: keys[AnyHashable(k)] = r
                    }
                }
                model.touch.frames = keys
                model.touch.stripFrames = strip
            }
        }
        .onAppear {
            if let fixed = keyboardFixedLanguage, typingLang != fixed { typingLang = fixed }  // its one language
            connectTouches()
            refreshShift()
            // the height that goes with what's showing (a search left open last time doesn't keep it tall)
            model.extraHeight = extraForPage
            #if DEBUG
            // App Group "debug-pressed" (e.g. "q,f"): show those keys held, for simulator screenshots
            if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Bridge.appGroup),
               let keys = try? String(contentsOf: dir.appendingPathComponent("debug-pressed"), encoding: .utf8) {
                pressed = Set(keys.split(separator: ",").map { Key.char(String($0).trimmingCharacters(in: .whitespacesAndNewlines)) })
            }
            // Xcode previews pick the page directly
            if let p = model.previewPage {
                page = p.hasPrefix("sym") ? .symbols : p.hasPrefix("num") ? .numbers : p.hasPrefix("emo") ? .emoji : .letters
                model.touch.isHidden = page == .emoji
            }
            // "debug-page": numbers|symbols, "debug-lang": uk|en
            if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Bridge.appGroup) {
                if let p = try? String(contentsOf: dir.appendingPathComponent("debug-page"), encoding: .utf8) {
                    page = p.hasPrefix("sym") ? .symbols : p.hasPrefix("num") ? .numbers : p.hasPrefix("emo") ? .emoji : .letters
                    // "search:<query>": emoji search with that query
                    if p.hasPrefix("search:") { startEmojiSearch(); searchQuery = String(p.dropFirst(7)) }
                }
                if keyboardFixedLanguage == nil, let l = try? String(contentsOf: dir.appendingPathComponent("debug-lang"), encoding: .utf8) {
                    typingLang = l.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            #endif
        }
        .onChange(of: model.contextTick) { connectTouches(); refreshShift() }  // also on reappearing
        .onChange(of: model.showsRecording, initial: true) { listeningSince = model.showsRecording ? Date() : nil }
        .onChange(of: page) {
            if page == .emoji { emojiSearch = false; searchQuery = "" }
            model.extraHeight = extraForPage
            connectTouches()
            // the emoji grid scrolls: plain SwiftUI touches there, the key surface steps aside
            model.touch.isHidden = page == .emoji
        }
        .onChange(of: shift) { connectTouches() }
        .onChange(of: capsLock) { connectTouches() }
        .onChange(of: typingLang) { connectTouches() }
        .onChange(of: model.topCompensation) { model.extraHeight = extraForPage }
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
    // MARK: emoji search

    /// how much taller the keyboard is while searching (search field + results above the keys, like Apple's)
    private static let searchExtra: CGFloat = 58  // field 40 + emoji row, ~8 pt gaps around it (like Apple's)
    /// the emoji page is taller too: Apple's proportions (54 pt rows, a 40 pt search field)
    private static let emojiExtra: CGFloat = searchExtra  // the same height as emoji search
    /// Room above the search field. After a keyboard switch iOS keeps a band above us (topCompensation) that
    /// already reads as that room; opened fresh there's none, so we add our own.
    static func searchTopRoom(_ model: KeyboardModel) -> CGFloat { model.topCompensation > 0 ? 0 : 8 }
    private var extraForPage: CGFloat {
        page == .emoji ? Self.emojiExtra + Self.searchTopRoom(model)
            : emojiSearch ? Self.searchExtra + Self.searchTopRoom(model) : 0
    }

    private func startEmojiSearch() {
        searchQuery = ""
        emojiSearch = true
        model.extraHeight = Self.searchExtra + Self.searchTopRoom(model)
        page = .letters
        shift = false
        capsLock = false
    }

    /// Ends the search: back to the emoji page (😀 / ✕), or to the letters ("done").
    private func endEmojiSearch(toLetters: Bool = false) {
        emojiSearch = false
        searchQuery = ""
        model.extraHeight = 0
        page = toLetters ? .letters : .emoji
        if toLetters { refreshShift() }
    }

    /// While searching, keys edit the query; returns false for keys that work as usual (shift, 123, mic, globe…).
    private func handleSearchKey(_ k: Key) -> Bool {
        switch k {
        case .char(let c):
            searchQuery += c.lowercased()
        case .space:
            if !searchQuery.isEmpty && !searchQuery.hasSuffix(" ") { searchQuery += " " }
        case .delete:
            model.click()
            if !searchQuery.isEmpty { searchQuery.removeLast() }
            repeatTimer?.invalidate()
            repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { _ in
                repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in
                    if !searchQuery.isEmpty { searchQuery.removeLast() }
                }
            }
        case .ret:
            model.click()
            endEmojiSearch(toLetters: true)  // done: back to typing
        case .searchCancel:
            model.click()
            searchQuery = ""
        case .searchResult(let i):
            let r = searchResults
            guard i < r.count else { return true }
            model.type(r[i])
            var recent = recentEmojiRaw.split(separator: " ").map(String.init).filter { $0 != r[i] }
            recent.insert(r[i], at: 0)
            recentEmojiRaw = recent.prefix(32).joined(separator: " ")
        default:
            return false
        }
        return true
    }

    /// Above the keys while searching, like Apple's: a full-width search field (ⓧ clears it), then a row of
    /// large matches (recently used while it's empty). The keyboard is `searchExtra` taller meanwhile.
    private var searchBar: some View {
        let results = searchResults
        return VStack(spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .medium)).foregroundStyle(.secondary)
                // the text starts exactly where the emoji page's "Search Emoji" does; the caret touches it
                if searchQuery.isEmpty {
                    Text("Search Emoji").font(.system(size: 18)).foregroundStyle(.secondary)
                        .overlay(alignment: .leading) {
                            Rectangle().fill(Color.mic).frame(width: 2, height: 22).offset(x: -3)  // caret, before it
                        }
                } else {
                    HStack(spacing: 0) {
                        Text(searchQuery.replacingOccurrences(of: " ", with: "\u{00A0}"))
                            .font(.system(size: 18)).foregroundStyle(.primary).lineLimit(1).truncationMode(.head)
                        // caret, touching the last letter (the font leaves ~1 pt after each glyph)
                        Rectangle().fill(Color.mic).frame(width: 2, height: 22).offset(x: -0.5)
                    }
                }
                Spacer(minLength: 0)
                if !searchQuery.isEmpty {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(.secondary)
                        .frame(width: 40, height: 40)
                        .background(GeometryReader { g in
                            Color.clear.preference(key: KeyFrames.self, value: [Key.searchCancel: g.frame(in: .global)])
                        })
                }
            }
            .padding(.leading, 12)
            .frame(height: 40)
            .background(Color.searchField, in: .capsule)
            // the same size and place as the emoji page's field (its page sits inside the rows' 6 pt margins)
            .padding(.horizontal, Self.sideMargin + 8)
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(i < results.count ? results[i] : "")
                        .font(.system(size: 34))
                        .frame(maxWidth: .infinity, maxHeight: 48)
                        .scaleEffect(pressed.contains(.searchResult(i)) ? 1.2 : 1)
                        .background(GeometryReader { g in
                            Color.clear.preference(key: KeyFrames.self, value: [Key.searchResult(i): g.frame(in: .global)])
                        })
                }
            }
            .overlay {
                if results.isEmpty { Text("No emoji").font(.system(size: 15)).foregroundStyle(.secondary) }
            }
            .frame(maxHeight: .infinity)  // centred in the room between the field and the keys
        }
        .padding(.top, 3 + 2 + Self.searchTopRoom(model))  // = the emoji page's field: rows' 3 pt + its 2 pt
        .padding(.bottom, 4)
        .frame(height: Self.calloutSpace + model.extraHeight - model.topCompensation, alignment: .top)
    }

    private var suggestionBar: some View {
        let items = model.suggestions
        return HStack(spacing: 0) {
            HStack(spacing: 0) {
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
            .accessibilityHint("Touch and hold for emoji")
            if model.needsGlobe {
                key(.globe, width: 43) { Image(systemName: "globe") }
            }
            // the mic (emoji: hold 123). Here, not in the strip: iOS sometimes keeps a band above the keyboard
            // that clips anything drawn near our top edge; the bottom row is never affected.
            key(.mic, width: 43, fill: .clear) {
                MicKeyFace(listening: model.showsRecording, finishing: model.finishing && !model.showsRecording, pressed: pressed.contains(.mic),
                           level: CGFloat(model.levels.last ?? 0), grey: model.micGrey)
            }
            key(.space, width: nil, function: false,
                fill: model.showsRecording ? (model.micGrey ? Color.micGreyTint : Color.mic).opacity(0.16) : nil) {
                ZStack {
                    if emojiSearch {
                        Color.clear  // searching: an empty space bar, as on Apple's
                    } else if model.showsRecording {
                        // recording and the language label cross-dissolve in place, through a blur
                        RecordingBar(model: model, startedAt: listeningSince ?? Date())
                            .transition(.blurReplace)
                    } else {
                        // the typing language, as on Apple's space bar; swipe it sideways to switch (it slides
                        // out with the swipe and the new one slides in, either way); after recording it fades in
                        ZStack {
                            // the outgoing language, sliding away while the new one slides in
                            if let out = labelLang {
                                Text(out == "uk" ? "Українська" : "English")
                                    .offset(x: outOffset)
                                    .opacity(outOpacity)
                            }
                            Text(typingLang == "uk" ? "Українська" : "English")
                                .offset(x: langOffset)
                                .opacity(langOpacity)
                        }
                        .font(.system(size: 16))
                        .foregroundStyle(.secondary)
                        // faint ‹ › at the sides: the space bar can be swiped to switch the language (not on a
                        // single-language keyboard)
                        .frame(maxWidth: .infinity)
                        .overlay {
                            if keyboardFixedLanguage == nil { HStack {
                                Image(systemName: "chevron.compact.left")
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.compact.right")
                            }
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 10)
                            .accessibilityHidden(true) }
                        }
                        .opacity(spaceMode == .trackpad ? 0 : 1)
                        .transition(.blurReplace)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // everything stays inside the key: nothing slides over the keys beside it
                .clipShape(RoundedRectangle(cornerRadius: Self.keyRadius, style: .continuous))
            }
            .animation(.smooth(duration: 0.2), value: model.showsRecording)  // into and out of recording, from the press
            .modifier(LanguageSwitchAction(typingLang: typingLang, action: switchLanguage))
            // search: a magnifying glass; inactive (dimmed) while a field that asks for it is empty, blue when an
            // action key (search, go, send…) can act, as on the system keyboard
            let retOn = emojiSearch || model.returnEnabled
            key(.ret, width: 93, fill: emojiSearch ? (pressed.contains(.ret) ? Color.micPressed : Color.mic)
                    : model.returnIsAction && retOn
                    ? (pressed.contains(.ret) ? Color.micPressed : Color.mic) : nil) {
                Group {
                    if emojiSearch {
                        Image(systemName: "checkmark").font(.system(size: 20, weight: .medium))  // done searching
                    } else if model.returnLabel == "return" {
                        Image(systemName: "return.left").font(.system(size: 20))
                    } else if model.returnLabel == "search" {
                        Image(systemName: "magnifyingglass").font(.system(size: 19, weight: .medium))
                    } else {
                        Text(model.returnLabel).font(.system(size: 16))
                    }
                }
                .foregroundStyle(emojiSearch || (model.returnIsAction && retOn) ? Color.white : Color.primary)
                .opacity(retOn ? 1 : 0.35)
            }
            .animation(.easeOut(duration: 0.15), value: retOn)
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
        case .emoji: "Emoji"
        case .suggestion(let i): i < model.suggestions.count ? model.suggestions[i].text : ""
        case .searchResult(let i): i < searchResults.count ? searchResults[i] : ""
        case .searchCancel: "Cancel search"
        }
    }

    // MARK: touches

    private func connectTouches() {
        model.typingLang = typingLang
        model.touch.down = { k in if let k = k.base as? Key { down(k) } }
        model.touch.up = { k in if let k = k.base as? Key { up(k) } }
        model.touch.moved = { k, d in if let k = k.base as? Key { moved(k, d) } }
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
        model.keyHaptic()
        pressedAt[k] = CACurrentMediaTime()
        withTransaction(Self.instant) { _ = pressed.insert(k) }
        if emojiSearch, handleSearchKey(k) { return }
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
        case .space where model.showsRecording:
            // while dictating, the space bar shows the recording: tapping it stops, like the mic key
            spaceMode = .stopsDictation
            model.micTapped()
        case .space:
            // what it does is decided by the finger: typed on release, swiped, or held for the trackpad
            spaceMode = .tap
            spaceDX = 0
            cursorX = 0
            spaceTimer?.invalidate()
            spaceTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { _ in
                guard pressed.contains(.space), spaceMode == .tap else { return }
                withAnimation(.easeOut(duration: 0.15)) { spaceMode = .trackpad }
                cursorX = spaceDX
                model.gestureHaptic()
            }
        case .delete:
            model.click()
            model.deleteKey()  // undoes an autocorrection, else deletes
            refreshShift()
            repeatTimer?.invalidate()
            deleteRepeats = 0
            deleteSwiped = false
            // 0.45 s before repeating, then ~12 deletes a second; after ~1 s of that, whole words (like iOS)
            repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { _ in
                repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { t in
                    deleteRepeats += 1
                    if deleteRepeats < 12 { return model.backspace() }
                    t.invalidate()
                    model.deleteWord()
                    repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in model.deleteWord() }
                }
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
            switchLanguage()
        case .mic:
            model.micHaptic()
            // tap: start/stop. Started and held past pushToTalk: talk while held, stops on release
            let wasOn = model.showsRecording || model.finishing
            model.micTapped()  // plays the begin/end dictation tone itself (no key click on top)
            micDownAt = wasOn ? nil : CACurrentMediaTime()
        case .ret:
            guard model.returnEnabled else { break }  // inactive while the field is empty
            model.newline()
            refreshShift()
        case .globe:
            model.nextKeyboard()
        case .emoji:
            model.click()
            page = .emoji
        case .suggestion(let i):
            if i < model.suggestions.count { model.apply(model.suggestions[i]) }
        case .searchResult, .searchCancel:
            break  // only while searching (handleSearchKey)
        }
    }

    /// A finger on k moved by d from where it landed.
    private func moved(_ k: Key, _ d: CGSize) {
        switch k {
        case .space:
            spaceDX = d.width
            switch spaceMode {
            case .tap:
                // moving before the hold: a swipe (switches the language on release)
                // (a single-language keyboard has nothing to swipe to: sideways is just a tap)
                if keyboardFixedLanguage == nil, abs(d.width) > 14 && abs(d.width) > abs(d.height) {
                    spaceMode = .swipe; spaceTimer?.invalidate()
                }
            case .trackpad:
                let steps = Int((d.width - cursorX) / Self.cursorStep)
                if steps != 0 {
                    model.moveCursor(steps)
                    cursorX += CGFloat(steps) * Self.cursorStep
                    model.gestureHaptic()
                }
            case .swipe, .stopsDictation:
                break
            }
        case .delete:
            // swipe left on delete: the rest of the word goes at once
            if !deleteSwiped && d.width < -30 && abs(d.width) > abs(d.height) {
                deleteSwiped = true
                repeatTimer?.invalidate(); repeatTimer = nil
                model.deleteWord()
                model.gestureHaptic()
                refreshShift()
            }
        default:
            break
        }
    }

    private func switchLanguage() {
        guard keyboardFixedLanguage == nil else { return }  // "Hovir English" / "Hovir Українська": fixed
        model.gestureHaptic()
        // the label: the old one slides out with the swipe, the new one in from the other side (both directions)
        let dir: CGFloat = spaceDX < 0 ? -1 : 1
        let distance: CGFloat = 26
        // the keys switch at once; the labels cross in one motion: old out with the swipe, new in from behind
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) {
            labelLang = typingLang
            outOffset = 0; outOpacity = 1
            typingLang = typingLang == "uk" ? "en" : "uk"
            langOffset = -distance * dir; langOpacity = 0
        }
        withAnimation(.smooth(duration: 0.2)) {
            outOffset = distance * dir; outOpacity = 0
            langOffset = 0; langOpacity = 1
        } completion: {
            labelLang = nil
        }
        page = .letters
        refreshShift()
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
        if k == .space {
            spaceTimer?.invalidate(); spaceTimer = nil
            switch spaceMode {
            case .tap:
                model.space()
                if page != .letters { page = .letters }  // like iOS: space after a number goes back to letters
                refreshShift()
            case .swipe:
                if abs(spaceDX) > 40 { switchLanguage() }
            case .trackpad:
                refreshShift()
            case .stopsDictation:
                break
            }
            withAnimation(.easeOut(duration: 0.15)) { spaceMode = .tap }
        }
        if k == .mic {
            if let at = micDownAt, CACurrentMediaTime() - at > Self.pushToTalk, model.showsRecording { model.micTapped() }
            micDownAt = nil
        }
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
