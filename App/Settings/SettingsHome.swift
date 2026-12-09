import AVFAudio
import SwiftUI

// Settings in Hovir's own look, every page alike (not iOS Settings' grouped list of coloured tiles, which App Review
// took for a copy of it, 5.2.5): flat cards on the page colour, a small-capitals heading over each, a line under
// it; rows with a glyph in one of Hovir's colours (no tile), their name, a line on what they do, their value.
// The parts are here; the pages are in SettingsView.swift. The rules: CLAUDE.md › UI.

/// The icon colours of Settings: bright and opaque, to sit behind a white symbol (each readable with white on it in
/// light and dark). Each area keeps its colour on every page. Text and values stay in the app's own colours.
enum SettingsTint {
    static let blue = Color.dynamic(light: 0x0A6CFF, dark: 0x1A7DFF)
    static let indigo = Color.dynamic(light: 0x4B3BFF, dark: 0x5E50FF)
    static let violet = Color.dynamic(light: 0x8A2BFF, dark: 0x9B45FF)
    static let pink = Color.dynamic(light: 0xFF1F6E, dark: 0xFF3A80)
    static let red = Color.dynamic(light: 0xFF2D20, dark: 0xFF3B30)
    static let amber = Color.dynamic(light: 0xFF7A00, dark: 0xFF8A00)
    static let green = Color.dynamic(light: 0x00B84A, dark: 0x14CC5C)
    static let teal = Color.dynamic(light: 0x00A6D6, dark: 0x0DB8E6)
    /// the less important rows: quiet, so the coloured ones lead
    static let grey = Color.dynamic(light: 0x8E8E95, dark: 0x8E8E95)
}

/// A settings page: its cards in a scroll view on the page colour, in the readable column. A sub-page with an
/// intro has its name inside the intro block (which stands where a large title would, so the page starts at the main
/// page's height); the name shows in the bar only once the block has scrolled away. Without one: a large title.
struct SettingsPage<Content: View>: View {
    /// what a sub-page is for: its icon and one sentence (the colour is the area's)
    struct Intro { let symbol: String; let text: String }

    let title: String
    /// the page's light, rising from the bottom as on the main screen: the area's colour
    var area: SettingsBackdrop.Tint = .grey
    var intro: Intro?
    @ViewBuilder var content: Content

    init(_ title: String, area: SettingsBackdrop.Tint = .grey, intro: Intro? = nil,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.area = area
        self.intro = intro
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Space.l) {
                if let intro {
                    SettingsIntro(title: title, symbol: intro.symbol, color: area.color ?? SettingsTint.blue,
                                  text: intro.text)
                }
                content
            }
            .padding(.horizontal, Space.l)
            .padding(.top, intro == nil ? Space.xs : Space.s)
            .padding(.bottom, Space.xl)
        }
        .readableColumn()
        .settingsBackground(area)
        .settingsTitle(title, inIntro: intro != nil)
    }
}

/// The page's title: large, or (`inIntro`) inside the page's intro block, shown small in the bar only once the block
/// has scrolled away.
private struct SettingsTitle: ViewModifier {
    let title: String
    let inIntro: Bool
    @State private var introGone = false

    func body(content: Content) -> some View {
        if inIntro {
            content
                .onScrollGeometryChange(for: Bool.self) { g in
                    g.contentOffset.y + g.contentInsets.top > 90
                } action: { _, gone in
                    withAnimation(.easeInOut(duration: 0.2)) { introGone = gone }
                }
                .navigationTitle(title.localized)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Text(title.localized).font(.headline).opacity(introGone ? 1 : 0)
                    }
                }
        } else {
            content
                .navigationTitle(title.localized)
                .navigationBarTitleDisplayMode(.large)
        }
    }
}

extension View {
    /// a Settings page's title: large, or inside its intro block (see `SettingsTitle`)
    func settingsTitle(_ title: String, inIntro: Bool) -> some View {
        modifier(SettingsTitle(title: title, inIntro: inIntro))
    }
}

/// The block at the top of a page: the area's icon, larger, the page's name and, under it, one sentence on what the
/// page is for (or, on the main page, the setup status), on glass tinted with the area's own colour.
struct SettingsIntro<Detail: View>: View {
    let title: String
    let symbol: String
    let color: Color
    @ViewBuilder var detail: Detail
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(color.gradient, in: .circle)
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title.localized)
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                detail
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        // the page's head: real Liquid Glass, tinted (one block a page, at its top: worth its cost, where the cards
        // under it are Liquid Glass lite)
        .glass(in: .rect(cornerRadius: Radius.surface, style: .continuous), tint: color.opacity(scheme == .dark ? 0.30 : 0.18))
    }
}

extension SettingsIntro where Detail == SettingsIntroText {
    init(title: String, symbol: String, color: Color, text: String) {
        self.init(title: title, symbol: symbol, color: color) { SettingsIntroText(text: text) }
    }
}

/// the intro's sentence
struct SettingsIntroText: View {
    let text: String
    var body: some View {
        Text(text.localized)
            .font(.subheadline)
            .foregroundStyle(.primary.opacity(0.75))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A heading over a card: small capitals, as History's day headings are its dividers. `beta`: the yellow Beta
/// badge after it.
struct SettingsHeading: View {
    let title: String
    var beta = false
    init(_ title: String, beta: Bool = false) { self.title = title; self.beta = beta }

    var body: some View {
        HStack(spacing: 6) {
            Text(title.localized.uppercased())
                .font(.caption.weight(.semibold))
                .kerning(0.8)
                .foregroundStyle(.secondary)
            if beta { BetaBadge() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.l)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The small yellow "Beta" capsule (Hovir's accent).
struct BetaBadge: View {
    var body: some View {
        Text("Beta")
            .font(.caption2.weight(.bold))
            .foregroundStyle(.black)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(Color.accent, in: .capsule)
    }
}

/// A flat card holding rows (separated by `SettingsDivider`).
struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .frame(maxWidth: .infinity)
            .settingsSurface()
    }
}

/// Settings' light, one for all its pages: the colour the pages show, changed smoothly (a cross-fade) as you move
/// between them, so a page never slides in with a light of its own. Opening Settings fades the main screen's blue to
/// grey; opening a page fades to its area's colour, and back.
@MainActor
final class SettingsBackdrop: ObservableObject {
    enum Tint: Hashable {
        /// the main screen's blue (where Settings is entered from)
        case rest, grey, blue, red, green, violet, amber, teal

        var color: Color? {
            switch self {
            case .rest: nil
            case .grey: SettingsTint.grey
            case .blue: SettingsTint.blue
            case .red: SettingsTint.red
            case .green: SettingsTint.green
            case .violet: SettingsTint.violet
            case .amber: SettingsTint.amber
            case .teal: SettingsTint.teal
            }
        }
    }

    @Published private(set) var tint: Tint = .rest
    /// the colour it's turning from
    private(set) var from: Tint = .rest
    /// how far the turn from `from` to `tint` has gone: 0 → 1 over each new fade (1 at rest). Kept here, not in each
    /// view: a view made mid-way (the tab come back to) had its own at 1 then 0 and never saw the animation to 1,
    /// staying on the old colour (Settings stayed blue when opened from the main screen)
    @Published private(set) var turn = 1.0
    /// a turn under way: the old colour is drawn under the new one only meanwhile
    @Published private(set) var turning = false
    /// counts the fades: a late end of an earlier one doesn't stop this one's old colour
    private var fades = 0
    static let fadeSeconds = 1.0
    /// the main screen's light laid over, gone (fadeFromMain)
    static let mainFadeSeconds = 0.4
    /// the main screen (Dictate, with its own light) was the last thing in view
    var atMain = false
    /// how much of the main screen's light is laid over the shared one (1 → 0 as a page comes from it)
    @Published private(set) var mainLight = 0.0

    /// A page came from the main screen, whose own light the shared one can't turn from: a copy of it laid over,
    /// faded away while the colour turns.
    func fadeFromMain() {
        guard atMain else { return }
        atMain = false
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { mainLight = 1 }
        DispatchQueue.main.async {
            // quicker than the colour's turn: the main screen's light is gone by the end of the tab's slide
            withAnimation(.easeOut(duration: Self.mainFadeSeconds)) { self.mainLight = 0 }
        }
    }
    /// the light a quarter dimmer than the main screen's ambient one: the settings are what you look at
    static let strength = 0.75

    /// a page came into view: its colour, faded in
    func show(_ t: Tint) {
        guard t != tint else { return }
        fades += 1
        let fade = fades
        var tr = Transaction(); tr.disablesAnimations = true
        withTransaction(tr) {
            from = tint
            tint = t
            turn = 0
            turning = true
        }
        // the next turn of the run loop, so the 0 is drawn before the animation to 1 (else the two coalesce)
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: Self.fadeSeconds)) { self.turn = 1 } completion: {
                if self.fades == fade { self.turning = false }
            }
        }
    }

    /// Settings' main page came into view: fade from where the light was (the tab left, or the page come back from)
    /// to grey.
    func enterMain() { show(.grey) }

    /// a colour's light (the main screen's blue for `.rest`)
    static func colors(_ t: Tint) -> ButtonLight.Colors { t.color.map(ButtonLight.colors) ?? ButtonLight.rest }
}

private struct SettingsBackdropKey: EnvironmentKey {
    static let defaultValue: SettingsBackdrop? = nil
}

extension EnvironmentValues {
    /// Settings' shared light (nil outside Settings: a page then draws its own, still)
    var settingsBackdrop: SettingsBackdrop? {
        get { self[SettingsBackdropKey.self] }
        set { self[SettingsBackdropKey.self] = newValue }
    }
}

/// The light itself: the page colour, the main screen's light (`ButtonLight`, still and dimmed) rising from the
/// bottom. A new colour is mixed in from the old one over a second: the colour itself turns, one light, never two
/// fading across each other (which dimmed through the dark between them). Nothing but the colour is animated: a
/// fade carried in the transaction also animated the light's first layout, sliding it in from the top-left corner.
/// The shared light as a page shows it: the backdrop, and the main screen's light over it while fading from there
/// (always there, unseen until needed: put in mid-slide, it was swept in from a corner).
struct SharedLight: View {
    @ObservedObject var backdrop: SettingsBackdrop
    var solid = false

    var body: some View {
        SettingsBackdropView(backdrop: backdrop, solid: solid)
            .overlay {
                ZStack {
                    solid ? Color(.systemGroupedBackground) : Color.page
                    ButtonLight(shades: true, dayPart: .now, ring: false)
                }
                .ignoresSafeArea()
                .opacity(backdrop.mainLight)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct SettingsBackdropView: View {
    @ObservedObject var backdrop: SettingsBackdrop
    /// History's solid cards: on the grouped grey
    var solid = false

    /// Two lights of fixed colours cross-faded by opacity, which the GPU only composites. Mixing the colours frame by
    /// frame (as before) redrew the large gradients on the main thread at every frame of the 1 s turn, twice
    /// (behind the sliding tab and inside its page): the tabs stuttered as they slid.
    var body: some View {
        ZStack {
            solid ? Color(.systemGroupedBackground) : Color.page
            if backdrop.turning { light(backdrop.from).opacity(1 - backdrop.turn) }
            light(backdrop.tint).opacity(backdrop.turn)
        }
        .ignoresSafeArea()
    }

    private func light(_ tint: SettingsBackdrop.Tint) -> some View {
        ButtonLight(fromBottom: 60, ambient: true, colors: SettingsBackdrop.colors(tint))
            .opacity(SettingsBackdrop.strength)
    }
}

private struct SettingsBackground: ViewModifier {
    let area: SettingsBackdrop.Tint
    @Environment(\.settingsBackdrop) private var backdrop
    @Environment(\.solidSurfaces) private var solid
    @Environment(\.tabSlide) private var slide
    func body(content: Content) -> some View {
        if let backdrop {
            content
                // held in place while the tab's screen slides in over it
                .background { SharedLight(backdrop: backdrop, solid: solid).offset(x: -slide.width, y: -slide.height) }
                .onAppear {
                    backdrop.fadeFromMain()
                    area == .grey ? backdrop.enterMain() : backdrop.show(area)
                }
        } else {
            content.background {
                ZStack {
                    // solid cards (History) sit on the grouped grey, as Apple's grouped lists; glass on the page
                    solid ? Color(.systemGroupedBackground) : Color.page
                    ButtonLight(fromBottom: 60, ambient: true, tint: area.color)
                        .opacity(SettingsBackdrop.strength)
                }
                .ignoresSafeArea()
                .offset(x: -slide.width, y: -slide.height)
            }
        }
    }
}

extension View {
    /// Settings' background: the shared light in Settings (its colour faded to `area` when the page appears; grey
    /// is the main page's), or a still one elsewhere.
    func settingsBackground(_ area: SettingsBackdrop.Tint) -> some View {
        modifier(SettingsBackground(area: area))
    }

    /// Settings' and History's surface: Liquid Glass, blurring the page's coloured light behind it (a material before
    /// iOS 26).
    func settingsSurface(cornerRadius: CGFloat = Radius.surface, tint: Color? = nil) -> some View {
        modifier(SettingsSurface(cornerRadius: cornerRadius, tint: tint))
    }
}

private struct SettingsSurface: ViewModifier {
    let cornerRadius: CGFloat
    var tint: Color? = nil

    func body(content: Content) -> some View {
        // real Liquid Glass, Settings' and History's alike (the owner's choice)
        content.glass(in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), tint: tint)
    }
}

/// "Liquid Glass lite" (History's content): a see-through card, the page's light showing a little through it, and a
/// hairline rim lit from the top; no shadow. Not real glass: a plain fill, the same pixel by pixel, so
/// a card drawn in slices (History's days) meets without a seam, and nothing changes shade as the list moves.
struct LiteGlass<S: InsettableShape>: View {
    let shape: S
    var tint: Color? = nil
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            // light: nearly white, so a card stands off the pale page as a grouped list's do (at 0.66 it all but
            // vanished once real glass's edge and shadow were gone)
            shape.fill(dark ? Color.white.opacity(0.10) : Color.white.opacity(0.88))
            if let tint { shape.fill(tint) }
            // the rim: lit along the top; in light mode a faint shade along the bottom gives the card its edge
            shape.strokeBorder(
                LinearGradient(colors: dark ? [.white.opacity(0.18), .white.opacity(0.05)] : [.white, .black.opacity(0.07)],
                               startPoint: .top, endPoint: .bottom),
                lineWidth: dark ? 1 : 0.75)
        }
    }
}

extension EnvironmentValues {
    /// Cards solid rather than Liquid Glass (History: its content isn't glass; Settings' is)
    @Entry var solidSurfaces = false
}

/// A heading (optional), a card of rows, a line under it (optional): one group on a page.
struct SettingsSection<Content: View, Footer: View>: View {
    var header: String?
    var beta = false
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    init(_ header: String? = nil, beta: Bool = false, @ViewBuilder content: () -> Content,
         @ViewBuilder footer: () -> Footer) {
        self.header = header
        self.beta = beta
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        VStack(spacing: Space.s) {
            if let header { SettingsHeading(header, beta: beta) }
            SettingsCard { content }
            footer
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.l)
        }
    }
}

extension SettingsSection where Footer == EmptyView {
    init(_ header: String? = nil, beta: Bool = false, @ViewBuilder content: () -> Content) {
        self.init(header, beta: beta, content: content) { EmptyView() }
    }
}

/// A hairline between rows, under their text (not their glyph); `inset: 16` between rows without a glyph.
struct SettingsDivider: View {
    var inset = SettingsRowLabel.textInset
    var body: some View {
        Divider().padding(.leading, inset)
    }
}

extension View {
    /// A row's padding and height (every row of a card: the same).
    func settingsRow() -> some View {
        padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(.rect)
    }
}

/// A row's glyph (in its colour, no tile) and its name, with the line on what it does under it.
struct SettingsRowLabel: View {
    static var textInset: CGFloat { 16 + SettingsGlyph.size + 14 }

    let title: String
    var detail: String?
    let symbol: String
    var color: Color = SettingsTint.blue
    var titleColor: Color = .primary
    var beta = false
    /// a language's tag in the glyph's place (`SettingsBadge`; empty: `symbol` drawn in the tag's shape)
    var badge: String? = nil

    var body: some View {
        HStack(spacing: 14) {
            if let badge {
                // 4 pt wider than a glyph: the text keeps its line with the rows around
                SettingsBadge(text: badge.isEmpty ? nil : badge, symbol: symbol, tinted: true).padding(.trailing, -4)
            } else {
                SettingsGlyph(symbol: symbol, color: color)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title.localized).foregroundStyle(titleColor)
                    if beta { BetaBadge() }
                }
                if let detail {
                    Text(detail.localized)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
        }
    }
}

/// A language's tag: its short code in a small capsule ("UA"), or a symbol in the same shape (the globe: several
/// languages). `tinted`: in the app's blue, where the tag is the row's value at a glance; else quiet, a label.
struct SettingsBadge: View {
    var text: String?
    var symbol = "globe"
    var tinted = false

    var body: some View {
        Group {
            if let text {
                Text(verbatim: text).font(.caption.weight(.bold)).monospaced()
            } else {
                Image(systemName: symbol).font(.system(size: 13, weight: .bold))
            }
        }
        .foregroundStyle(tinted ? Color.brand : Color.primary)
        .contentTransition(.opacity)
        .frame(width: 34, height: 24)
        .background((tinted ? Color.brand.opacity(0.14) : Color.primary.opacity(0.08)), in: .capsule)
        .accessibilityHidden(true)
    }
}

/// A row's icon, Apple-style: a white SF Symbol (filled variant) on a solid circle of its bright colour, with the
/// system's own subtle top-to-bottom gradient of that colour (`Color.gradient`: same hue, not pastel). Colour for
/// the settings that matter most; grey for the rest. Always a circle, never a rounded square (iOS Settings, 5.2.5). Always a circle: never a rounded square (iOS Settings' tiles, App Review 5.2.5).
struct SettingsGlyph: View {
    static let size: CGFloat = 30
    let symbol: String
    var color: Color = SettingsTint.blue

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .semibold))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(.white)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: Self.size, height: Self.size)
            .background(color.gradient, in: .circle)
            .accessibilityHidden(true)
    }
}

/// A row: its label, its current value at the right, a chevron when it opens a page.
struct SettingsRow<Value: View>: View {
    let title: String
    var detail: String?
    let symbol: String
    var color: Color = SettingsTint.blue
    var titleColor: Color = .primary
    var chevron = true
    @ViewBuilder var value: Value

    var body: some View {
        HStack(spacing: 14) {
            SettingsRowLabel(title: title, detail: detail, symbol: symbol, color: color, titleColor: titleColor)
            Spacer(minLength: Space.s)
            value
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .settingsRow()
    }
}

extension SettingsRow where Value == EmptyView {
    init(title: String, detail: String? = nil, symbol: String, color: Color = SettingsTint.blue,
         titleColor: Color = .primary, chevron: Bool = true) {
        self.init(title: title, detail: detail, symbol: symbol, color: color, titleColor: titleColor,
                  chevron: chevron) { EmptyView() }
    }
}

/// A row with a switch.
struct SettingsToggle: View {
    let title: String
    var detail: String?
    let symbol: String
    var color: Color = SettingsTint.blue
    var beta = false
    @Binding var isOn: Bool

    init(_ title: String, detail: String? = nil, symbol: String, color: Color = SettingsTint.blue,
         beta: Bool = false, isOn: Binding<Bool>) {
        self.title = title; self.detail = detail; self.symbol = symbol; self.color = color; self.beta = beta
        _isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            SettingsRowLabel(title: title, detail: detail, symbol: symbol, color: color, beta: beta)
        }
        .tint(Color.brand)
        .settingsRow()
    }
}

/// A row choosing one of a few values: the choice at the right, a menu on a tap.
struct SettingsPicker<Selection: Hashable, Options: View>: View {
    let title: String
    var detail: String?
    let symbol: String
    var color: Color = SettingsTint.blue
    @Binding var selection: Selection
    @ViewBuilder var options: Options

    /// a language's tag in the glyph's place (`SettingsRowLabel.badge`)
    var badge: String?

    init(_ title: String, detail: String? = nil, symbol: String, color: Color = SettingsTint.blue, badge: String? = nil,
         selection: Binding<Selection>, @ViewBuilder options: () -> Options) {
        self.title = title; self.detail = detail; self.symbol = symbol; self.color = color; self.badge = badge
        _selection = selection
        self.options = options()
    }

    var body: some View {
        HStack(spacing: Space.s) {
            SettingsRowLabel(title: title, detail: detail, symbol: symbol, color: color, badge: badge)
            Spacer(minLength: Space.s)
            // the menu at its own width, the label the rest: measured once, at the width it's drawn at (a menu
            // sized by the HStack's rounds left the row taller than its text, a gap under it)
            Picker(selection: $selection) { options } label: { Text(title.localized) }
                .pickerStyle(.menu)
                .labelsHidden()
                .tint(.secondary)
                .fixedSize()
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
    }
}

/// A chosen row's own setting, right under it and in line with its text: no glyph and no line between, so it reads
/// as part of the row above. A short label and its few values side by side, one tap each.
struct SettingsSegments<Selection: Hashable>: View {
    let title: String
    let values: [Selection]
    @Binding var selection: Selection
    let label: (Selection) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.localized).font(.footnote).foregroundStyle(.secondary)
            Picker(title.localized, selection: $selection) {
                ForEach(values, id: \.self) { Text(label($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .padding(.leading, SettingsRowLabel.textInset)
        .padding(.trailing, 16)
        .padding(.top, 2)
        .padding(.bottom, 14)
    }
}

/// A picker's option that is a colour: a dot of that colour beside its name, in the menu and on the row. (A menu
/// tints symbols like its text, so the dot is an image that keeps its own colour.)
struct SettingsColorOption: View {
    let title: String
    let color: UIColor

    var body: some View {
        Label {
            Text(title.localized)
        } icon: {
            Image(uiImage: (UIImage(systemName: "circle.fill") ?? UIImage()).withTintColor(color, renderingMode: .alwaysOriginal))
        }
    }
}

/// One of a card's choices (only one is chosen): its name, a blue tick on the chosen one. `symbol`: its glyph too,
/// in `color` on the chosen one and grey on the others (choices that differ in kind, each worth a picture).
/// `speed` and `drawback`: two lines in place of `detail`, each with its small sign (how fast, what it costs), for
/// choices that trade one for the other.
struct SettingsChoice: View {
    let title: String
    var detail: String? = nil
    var symbol: String? = nil
    var color: Color = SettingsTint.blue
    var speed: String? = nil
    var drawback: String? = nil
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if let symbol { SettingsGlyph(symbol: symbol, color: selected ? color : SettingsTint.grey) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title.localized).foregroundStyle(.primary)
                    if let detail { Text(detail.localized).font(.footnote).foregroundStyle(.secondary) }
                    if let speed { note(speed, sign: "timer") }
                    if let drawback { note(drawback, sign: "minus.circle") }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if selected {
                    Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Color.brand)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .settingsRow()
        }
        .buttonStyle(SettingsRowPress())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func note(_ text: String, sign: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: sign).font(.caption2.weight(.semibold)).frame(width: 13)
            Text(text.localized).fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}

/// A row doing something (not opening a page); `destructive`: red, with a bin (always asked first by the caller).
struct SettingsAction: View {
    let title: String
    var detail: String?
    var symbol: String
    var color: Color = SettingsTint.blue
    var destructive = false
    let action: () -> Void

    init(_ title: String, detail: String? = nil, symbol: String? = nil, color: Color = SettingsTint.blue,
         destructive: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.detail = detail
        self.symbol = symbol ?? (destructive ? "trash.fill" : "circle")
        self.color = destructive ? SettingsTint.red : color
        self.destructive = destructive
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            SettingsRow(title: title, detail: detail, symbol: symbol, color: color,
                        titleColor: destructive ? SettingsTint.red : .primary, chevron: false)
        }
        .buttonStyle(SettingsRowPress())
    }
}

/// Show More / Show Less under a list cut to its first few rows.
struct SettingsShowMore: View {
    @Binding var showAll: Bool

    var body: some View {
        Button {
            withAnimation(.smooth(duration: 0.3)) { showAll.toggle() }
        } label: {
            HStack(spacing: 4) {
                Text(showAll ? "Show Less" : "Show More")
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(showAll ? 180 : 0))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.brand)
            .settingsRow()
        }
        .buttonStyle(SettingsRowPress())
    }
}

/// A download in progress as a row: what, the bar, how far.
struct SettingsProgressRow: View {
    let title: String
    let progress: Double
    let note: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            SettingsGlyph(symbol: "arrow.down", color: SettingsTint.blue)
            VStack(alignment: .leading, spacing: 6) {
                Text(title.localized)
                ProgressView(value: progress).tint(Color.brand)
                Text(note).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .settingsRow()
    }
}

/// A row's press: a highlight across it while held (as History's cards).
struct SettingsRowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.primary.opacity(configuration.isPressed ? 0.08 : 0))
            .animation(configuration.isPressed ? nil : .easeOut(duration: 0.3), value: configuration.isPressed)
    }
}

/// Settings › About: is Hovir set up? A card of its own, set apart quietly by a pale wash of its colour (not a solid
/// block): green when everything is ready (a seal), amber while something's left (what, and the next step's button).
struct SetupStatusIntro: View {
    let keyboardReady: Bool
    @ObservedObject private var natural = NaturalVoice.shared
    @State private var mic = AVAudioApplication.shared.recordPermission
    @Environment(\.scenePhase) private var scenePhase

    init(keyboardReady: Bool) { self.keyboardReady = keyboardReady }

    private var voiceReady: Bool { natural.status == .installed }

    /// what's left, in order
    private var left: [String] {
        (keyboardReady ? [] : ["Hovir Keyboard"]) + (mic == .granted ? [] : ["Microphone"])
            + (voiceReady ? [] : ["Natural voice"])
    }

    /// quiet when all is well (grey glass, a green tick); amber when something is left to do
    private var tint: Color { left.isEmpty ? SettingsTint.grey : SettingsTint.amber }

    var body: some View {
        SettingsIntro(title: left.isEmpty ? "Ready to dictate" : "Almost ready",
                      symbol: left.isEmpty ? "checkmark" : "exclamationmark", color: left.isEmpty ? SettingsTint.green : tint) {
            VStack(alignment: .leading, spacing: 8) {
                SettingsIntroText(text: left.isEmpty ? "Everything is set up on this iPhone."
                                  : String(format: "Still to do: %@".localized,
                                           left.map(\.localized).joined(separator: " · ")))
                next
            }
        }
        .accessibilityElement(children: .contain)
        .onChange(of: scenePhase) { if scenePhase == .active { mic = AVAudioApplication.shared.recordPermission } }
        .animation(.smooth, value: left)
    }

    /// The next step's one button: add the keyboard, allow the microphone, get the voice (or how far it's got).
    @ViewBuilder private var next: some View {
        if !keyboardReady {
            step("Set Up") { openSettings() }
        } else if mic != .granted {
            step(mic == .denied ? "Set Up" : "Allow") {
                if mic == .undetermined {
                    AVAudioApplication.requestRecordPermission { _ in
                        Task { @MainActor in mic = AVAudioApplication.shared.recordPermission }
                    }
                } else {
                    openSettings()
                }
            }
        } else if case .downloading(let p) = natural.status {
            Text(verbatim: "\(Int(p * 100))%").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
        } else if !voiceReady {
            NavigationLink { VoiceSettings() } label: { pill("Get") }
                .buttonStyle(.plain)
        }
    }

    /// the next step: a small capsule in the card's colour
    private func pill(_ title: String) -> some View {
        Text(title.localized)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(tint, in: .capsule)
    }

    private func step(_ title: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) { pill(title) }
            .buttonStyle(.plain)
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}
