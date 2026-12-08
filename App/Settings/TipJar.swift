import StoreKit
import SwiftUI

/// "Support Hovir": optional tips through In-App Purchase (consumables that unlock nothing; App Review
/// guideline 3.1.1 allows tipping the developer this way). Products are set up in App Store Connect with
/// these ids; Hovir.storekit mirrors them for local testing.
@MainActor
final class TipJar: ObservableObject {
    static let shared = TipJar()

    static let productIDs = ["com.mju5bgnrys.hovir.tip.small", "com.mju5bgnrys.hovir.tip.medium",
                             "com.mju5bgnrys.hovir.tip.large"]

    enum State: Equatable { case loading, ready, unavailable, purchasing(String), thanked }

    @Published private(set) var products: [Product] = []
    @Published private(set) var state: State = .loading
    /// this person has tipped (here, or ever on this Apple Account: the purchase history includes consumables,
    /// SKIncludeConsumableInAppPurchaseHistory): Settings thanks them with the heart badge
    @Published private(set) var tipped = UserDefaults.standard.bool(forKey: "tipped") {
        didSet { UserDefaults.standard.set(tipped, forKey: "tipped") }
    }
    /// a tip that just went through, to celebrate on the card: its size (0 coffee, 1 cake, 2 gift) and when
    struct Celebration: Equatable { let size: Int; let at: Date }
    @Published private(set) var celebration: Celebration?
    private var updates: Task<Void, Never>?

    private init() {
        // tips bought elsewhere (another device, Ask to Buy approved later) arrive here: finish them
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result {
                    await t.finish()
                    self?.thank(for: t.productID)
                }
            }
        }
    }

    /// Tries again each time Settings opens while nothing has loaded (the App Store may have been unreachable).
    func load() async {
        await checkHistory()
        guard products.isEmpty else { return }
        state = .loading
        do {
            let found = try await Product.products(for: Self.productIDs)
            products = found.sorted { $0.price < $1.price }
            state = products.isEmpty ? .unavailable : .ready
        } catch {
            state = .unavailable
        }
    }

    func buy(_ product: Product) async {
        state = .purchasing(product.id)
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await transaction.finish()
                thank(for: product.id)
            case .success(.unverified), .pending, .userCancelled:
                state = .ready
            @unknown default:
                state = .ready
            }
        } catch {
            state = .ready
        }
    }

    /// A tip went through: thanked, and celebrated by its size.
    private func thank(for productID: String) {
        state = .thanked
        tipped = true
        celebration = Celebration(size: Self.productIDs.firstIndex(of: productID) ?? 1, at: Date())
    }

    #if DEBUG
    /// HOVIR_CELEBRATE=0/1/2: 3 s after Settings opens, as if a coffee / cake / gift tip had just gone through
    /// (with HOVIR_TIPPED=0: the pitch first, then the thanks and its burst)
    func celebrateIfAsked() async {
        guard let v = ProcessInfo.processInfo.environment["HOVIR_CELEBRATE"], let size = Int(v) else { return }
        try? await Task.sleep(for: .seconds(3))
        thank(for: Self.productIDs[min(max(size, 0), 2)])
    }
    #endif

    /// A tip in the purchase history (an earlier install, another device): thanked here too.
    private func checkHistory() async {
        #if DEBUG
        // HOVIR_TIPPED=1: thanked (the heart badge); =0: never tipped (the pitch and its sparkles)
        if let v = ProcessInfo.processInfo.environment["HOVIR_TIPPED"] { tipped = v != "0"; return }
        #endif
        guard !tipped else { return }
        for await result in Transaction.all {
            if case .verified(let t) = result, Self.productIDs.contains(t.productID) { tipped = true; return }
        }
    }

    /// The tip's glyph by size, in price order, as on its App Store image (`Tools/appstore/tip-images.swift`): a
    /// white coffee on amber, a cake on pink, a gift on violet.
    static let glyphs: [(symbol: String, color: Color)] = [("cup.and.saucer.fill", SettingsTint.amber),
                                                           ("birthday.cake.fill", SettingsTint.pink),
                                                           ("gift.fill", SettingsTint.violet)]
    static func glyph(for productID: String) -> (symbol: String, color: Color) {
        glyphs[min(productIDs.firstIndex(of: productID) ?? 2, 2)]
    }
}

/// Settings section: three tip buttons with their local prices, a thank-you once one goes through.
struct TipJarSection: View {
    /// a flat card of its own (Hovir Settings' main page), not a Form section
    var card = false
    @ObservedObject private var jar = TipJar.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var celebrating: TipJar.Celebration?
    /// a supporter's tips are put away; "Tip again" brings them back
    @State private var tipAgain = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // not offered at all when the App Store has no tips to sell right now (offline, or not set up yet):
        // no dead section
        Group { if jar.state != .unavailable || Self.demo { section } }
            .task { await jar.load() }
            #if DEBUG
            .task { await jar.celebrateIfAsked() }   // not after load: the store may never answer in the simulator
            #endif
            // a tip that just went through: the burst over the card while it lasts, then gone
            .onChange(of: jar.celebration) { _, new in
                guard let new else { return }
                celebrating = reduceMotion ? nil : new
                tipAgain = false   // thanked: the tips put away again
                AccessibilityNotification.Announcement("Thank you for supporting Hovir!".localized).post()
            }
            .task(id: celebrating?.at) {
                guard celebrating != nil else { return }
                try? await Task.sleep(for: .seconds(TipCelebration.duration))
                celebrating = nil
            }
            .sensoryFeedback(.success, trigger: jar.celebration?.at)
            .zIndex(celebrating == nil ? 0 : 1)   // its burst flies over the sections around it
    }

    /// DEBUG HOVIR_TIPS_DEMO=1: the three tips drawn with App Store Connect's prices, without a store (the App
    /// Review screenshot, from a simulator that wasn't started from Xcode)
    private static var demo: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["HOVIR_TIPS_DEMO"] != nil
        #else
        false
        #endif
    }

    /// the pitch's words going and the thanks coming: the old ones fade out at once, the new ones in just after
    /// (crossfading, the two texts sat on top of each other for a moment)
    private static let swap = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.35).delay(0.15)),
        removal: .opacity.animation(.easeIn(duration: 0.12)))

    /// The tips as drawn: the store's products, or the demo's prices.
    private var tips: [(id: String, glyph: (symbol: String, color: Color), price: String, label: String, product: Product?)] {
        if Self.demo {
            return zip(TipJar.productIDs, ["$0.99", "$4.99", "$49.99"]).map { ($0, TipJar.glyph(for: $0), $1, $1, nil) }
        }
        return jar.products.map { ($0.id, TipJar.glyph(for: $0.id), $0.displayPrice, "\($0.displayName), \($0.displayPrice)", $0) }
    }

    /// A plain row like the rest of Settings, set apart by its heart and a few sparkles: the pitch and the
    /// three tips. Once this person has tipped: thanks, the heart badge, and the tips put away behind a small
    /// "Tip again".
    private var section: some View {
        let sparkles = !jar.tipped
        let ink: Color = .primary
        let soft: Color = .secondary
        let content = VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    // a supporter gets Hovir's heart badge, and thanks in place of the pitch
                    if jar.tipped {
                        HeartBadge(size: 42)
                            .transition(.scale(scale: 0.2).combined(with: .opacity))
                    } else {
                        // Settings' icon style, larger: a white heart on a pink circle (never a square tile)
                        Image(systemName: "heart.fill")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(SettingsTint.pink.gradient, in: .circle)
                            .symbolEffect(.breathe.pulse, options: .repeat(.periodic(delay: 2.5)))
                            .transition(.scale(scale: 1.3).combined(with: .opacity))
                    }
                    Text(jar.tipped ? "Thank you for supporting Hovir!" : "Support Hovir")
                        .font(jar.tipped ? .headline : .title3.weight(.bold))
                        .foregroundStyle(ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .id(jar.tipped).transition(Self.swap)
                }
                .padding(.trailing, sparkles ? 64 : 0)   // the stars' corner
                Text(jar.tipped ? "Your tip keeps it free, private and growing."
                                : "Hovir is free, with no ads and no account. If it helps you, a tip keeps it going. Tips are optional and don't unlock anything.")
                    .font(.footnote)
                    .foregroundStyle(soft)
                    .fixedSize(horizontal: false, vertical: true)
                    .id(jar.tipped).transition(Self.swap)
                if jar.tipped && !tipAgain {
                    Button("Tip again") { tipAgain = true }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.brand)
                        .buttonStyle(.plain)
                        .transition(.opacity)
                } else if jar.state == .loading && !Self.demo {
                    HStack { ProgressView().tint(ink); Text("Loading…").foregroundStyle(soft) }
                } else {
                    HStack(spacing: Space.s) {
                        ForEach(tips, id: \.id) { tip in
                            Button {
                                if let product = tip.product { Task { await jar.buy(product) } }
                            } label: {
                                VStack(spacing: 5) {
                                    if jar.state == .purchasing(tip.id) {
                                        ProgressView().tint(ink).frame(width: 34, height: 34)
                                    } else {
                                        // Settings' icon style, as on the tip's App Store image
                                        Image(systemName: tip.glyph.symbol)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .frame(width: 34, height: 34)
                                            .background(tip.glyph.color.gradient, in: .circle)
                                    }
                                    Text(tip.price).font(.footnote.weight(.semibold))
                                }
                                .foregroundStyle(ink)
                                .frame(maxWidth: .infinity, minHeight: 74)
                                .tipTile()
                                .contentShape(.rect)
                            }
                            .buttonStyle(PressableStyle())
                            .disabled(!Self.demo && jar.state != .ready)
                            .accessibilityLabel(tip.label)
                        }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                }
            }
            .padding(TipCard.padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            // from the pitch to the thanks: the badge pops in, the card settles to its new height
            .animation(reduceMotion ? .easeInOut(duration: 0.3) : .spring(duration: 0.6, bounce: 0.45), value: jar.tipped)
            .animation(reduceMotion ? .easeInOut(duration: 0.25) : .spring(duration: 0.4, bounce: 0.15), value: tipAgain)
            .overlay {
                if let c = celebrating {
                    // reaching well past the card, so the burst isn't cut at its edges
                    GeometryReader { g in
                        TipCelebration(start: c.at, size: c.size,
                                       origin: CGPoint(x: 160 + TipCard.padding + 21, y: 260 + TipCard.padding + 21),
                                       dark: scheme == .dark)
                            .frame(width: g.size.width + 320, height: g.size.height + 520)
                            .offset(x: -160, y: -260)
                    }
                }
            }
            .background(alignment: .topTrailing) {
                if sparkles {
                    // the stars and their light kept inside the card
                    Sparkles()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .clipShape(.rect(cornerRadius: TipCard.corner, style: .continuous))
                }
            }
        return Group {
            if card {
                content.settingsSurface(cornerRadius: TipCard.corner)  // glass, as every Settings card
            } else {
                Section { content.listRowInsets(EdgeInsets()) }
            }
        }
    }
}

/// The tip card's measures: its corner (iOS 26's grouped list rows) and the padding inside it.
private enum TipCard {
    static let corner: CGFloat = Radius.surface
    static let padding: CGFloat = 18
}

private extension View {
    /// a tip's tile: a plain grey fill, the same radius at every corner (the card's less its padding, so they
    /// sit evenly inside it)
    func tipTile() -> some View {
        background(Color.primary.opacity(0.06),
                   in: .rect(cornerRadius: TipCard.corner - TipCard.padding + 4, style: .continuous))
    }
}

/// The card's corner, beside the title. Light: sakura petals in the heart's pink drifting down through it; dark: a
/// small cluster of stars. Either way all of it stays in the title row: nothing moves behind the explanation.
/// Petals: each drawn by hand with the notch at its tip, deeper pink at its base, paler at its edge; falling on a
/// period of its own (7-11 s), swaying, turning and tumbling (it narrows and widens as it flips), fading in at the
/// top and out before the explanation, over a faint pink light on the glass.
/// Stars: drawn by hand, four-pointed with drawn-in sides, a white-hot middle going to the app's gold, each with a
/// soft glow of its own; a few specks of dust; under them a faint warm light on the glass. Each star twinkles slowly
/// on a rhythm of its own (size, brightness, a slight turn), and every few seconds one of them, in turn, catches the
/// light: it swells and two thin rays cross it, then it settles.
/// Still with Reduce Motion; paused off screen. Was one SF Symbol ("sparkles") breathing, which read as a
/// placeholder; before that, separate SF stars twinkling.
private struct Sparkles: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var onScreen = true
    private var petals: Bool { scheme == .light }

    /// a petal: its line across (x, in the 176 × 132 pt corner), size, fall period and phase, sway, spin, tumble
    private struct Petal { let x, size, period, phase, sway, spin, tumble: Double }
    private static let petalList: [Petal] = [
        Petal(x: 120, size: 16, period: 9.0, phase: 0.00, sway: 12, spin: 38, tumble: 2.6),
        Petal(x: 70, size: 12, period: 10.5, phase: 0.31, sway: 9, spin: -52, tumble: 3.4),
        Petal(x: 152, size: 13.5, period: 8.2, phase: 0.58, sway: 10, spin: 44, tumble: 2.2),
        Petal(x: 98, size: 11, period: 11.0, phase: 0.79, sway: 14, spin: -30, tumble: 3.0),
        Petal(x: 40, size: 9.5, period: 9.6, phase: 0.45, sway: 8, spin: 60, tumble: 2.8),
        Petal(x: 138, size: 11.5, period: 7.4, phase: 0.16, sway: 11, spin: -46, tumble: 2.4),
        Petal(x: 160, size: 9, period: 10.0, phase: 0.92, sway: 7, spin: 34, tumble: 3.6),
    ]
    /// the title row's height and the card's padding above it: the petals are gone before the explanation (74 pt down)
    static let petalArea = CGSize(width: 176, height: TipCard.padding + 60)

    /// a star: where (in the cluster's 130 × 70 pt: the title row, above the explanation), its radius, its twinkle's
    /// period and phase
    private struct Star { let x, y, r, period, phase: Double }
    private static let stars: [Star] = [
        Star(x: 82, y: 34, r: 11, period: 4.2, phase: 0.0),
        Star(x: 108, y: 15, r: 6.5, period: 3.1, phase: 1.7),
        Star(x: 56, y: 15, r: 5, period: 3.7, phase: 3.9),
        Star(x: 112, y: 52, r: 4, period: 2.9, phase: 2.4),
        Star(x: 38, y: 42, r: 3.2, period: 3.4, phase: 5.1),
    ]
    /// specks of dust: (x, y, radius)
    private static let dust: [(Double, Double, Double)] = [
        (68, 56, 1.3), (96, 62, 1.0), (24, 20, 1.1), (122, 34, 1.2), (44, 62, 0.9), (88, 5, 1.0),
    ]
    static let size = CGSize(width: 130, height: 70)
    /// one star catches the light every `glintEvery` seconds, for `glintFor`
    private static let glintEvery = 3.2, glintFor = 0.9

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion || !onScreen)) { timeline in
            let t = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in if petals { drawPetals(&context, t: t, size: size) } else { draw(&context, t: t) } }
        }
        .frame(width: area.width, height: area.height)
        .background(alignment: .topTrailing) {
            // a faint light on the glass from the corner: pink under the petals, warm under the stars
            let (tint, at, strength) = petals ? (SettingsTint.pink, CGPoint(x: 128, y: 14), 0.13)
                                              : (Color.accent, CGPoint(x: 82, y: 26), 0.2)
            RadialGradient(colors: [tint.opacity(strength), tint.opacity(strength / 3), .clear],
                           center: .center, startRadius: 0, endRadius: 120)
                .frame(width: 240, height: 240)
                .offset(x: at.x - (area.width - 120), y: at.y - 120)   // its middle on `at`
        }
        .padding(.top, petals ? 0 : TipCard.padding - 14)
        .padding(.trailing, 2)
        .onScrollVisibilityChange(threshold: 0.05) { onScreen = $0 }
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var area: CGSize { petals ? Self.petalArea : Self.size }

    private func drawPetals(_ context: inout GraphicsContext, t: Double, size: CGSize) {
        let deep = Color(red: 1, green: 0.40, blue: 0.60), pale = Color(red: 1, green: 0.82, blue: 0.88)
        for (i, p) in Self.petalList.enumerated() {
            // how far down its fall (0…1); still with Reduce Motion: spread along their falls
            let u = reduceMotion ? (0.15 + 0.1 * Double(i)).truncatingRemainder(dividingBy: 0.8)
                                 : (t / p.period + p.phase).truncatingRemainder(dividingBy: 1)
            let fade = min(u / 0.12, 1, (1 - u) / 0.4)
            guard fade > 0 else { continue }
            let y = -14 + u * (size.height + 2)   // faded out by the time it's level with the text
            let x = p.x - 26 * u + p.sway * sin(2 * .pi * t / (p.period * 0.42) + p.phase * 9)   // a breeze to the left
            let turn = Angle.degrees(p.phase * 360 + p.spin * t)
            let flip = 0.3 + 0.7 * abs(cos(2 * .pi * t / p.tumble + p.phase * 5))   // tumbling: seen edge on, then flat
            let shape = TipShapes.petal(size: p.size)
                .applying(CGAffineTransform(scaleX: flip, y: 1).concatenating(CGAffineTransform(rotationAngle: turn.radians)))
                .offsetBy(dx: x, dy: y)
            context.drawLayer { glow in
                glow.addFilter(.blur(radius: 2.5))
                glow.fill(shape, with: .color(deep.opacity(0.25 * fade)))
            }
            let base = CGPoint(x: x + sin(turn.radians) * p.size * -0.5, y: y + cos(turn.radians) * p.size * 0.5)
            context.fill(shape, with: .radialGradient(
                Gradient(stops: [.init(color: deep.opacity(0.95 * fade), location: 0), .init(color: Color(red: 1, green: 0.70, blue: 0.80).opacity(0.92 * fade), location: 0.45),
                                 .init(color: pale.opacity(0.9 * fade), location: 1)]),
                center: base, startRadius: 0, endRadius: p.size * 1.1))
        }
    }

    private func draw(_ context: inout GraphicsContext, t: Double) {
        let gold = Color.accent, warm = Color(red: 1, green: 0.74, blue: 0.16)
        for (x, y, r) in Self.dust {
            let a = reduceMotion ? 0.5 : 0.35 + 0.3 * sin(t * 1.3 + x * 0.21)
            context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)),
                         with: .color(gold.opacity(a)))
        }
        // which star glints now, and how far into it (0…1), from the clock: each in turn
        let cycle = t / Self.glintEvery, which = Int(cycle) % Self.stars.count
        let into = (cycle - floor(cycle)) * Self.glintEvery / Self.glintFor
        for (i, s) in Self.stars.enumerated() {
            let w = sin(2 * .pi * t / s.period + s.phase)            // -1…1
            let glint = !reduceMotion && i == which && into < 1 ? sin(.pi * into) : 0   // 0…1…0
            let r = s.r * (0.84 + 0.16 * w + 0.45 * glint)
            let bright = 0.72 + 0.28 * w * (reduceMotion ? 0 : 1) + 0.28 * glint
            let turn = Angle.degrees(7 * sin(2 * .pi * t / (s.period * 2.3) + s.phase))
            let star = TipShapes.star(r: r).applying(CGAffineTransform(rotationAngle: turn.radians))
                .offsetBy(dx: s.x, dy: s.y)
            // its glow
            context.drawLayer { glow in
                glow.addFilter(.blur(radius: r * 0.55))
                glow.fill(star, with: .color(gold.opacity(0.75 * min(bright, 1))))
            }
            // the star: white-hot in the middle, gold at its points
            context.fill(star, with: .radialGradient(
                Gradient(stops: [.init(color: .white, location: 0), .init(color: Color(red: 1, green: 0.96, blue: 0.78), location: 0.22),
                                 .init(color: gold, location: 0.6), .init(color: warm, location: 1)]),
                center: CGPoint(x: s.x, y: s.y), startRadius: 0, endRadius: r))
            // catching the light: two thin rays across it, longer than the star, fading out at their ends
            if glint > 0 {
                let len = min(r * (1.3 + 1.3 * glint), 20)
                for horizontal in [true, false] {
                    let a = CGPoint(x: s.x - (horizontal ? len : 0), y: s.y - (horizontal ? 0 : len))
                    // the ray down stops above the explanation
                    let b = CGPoint(x: s.x + (horizontal ? len : 0), y: s.y + (horizontal ? 0 : min(len, Self.size.height - 2 - s.y)))
                    var ray = Path(); ray.move(to: a); ray.addLine(to: b)
                    context.stroke(ray, with: .linearGradient(
                        Gradient(stops: [.init(color: warm.opacity(0), location: 0), .init(color: warm.opacity(0.55 * glint), location: 0.22),
                                         .init(color: warm.opacity(glint), location: 0.5), .init(color: warm.opacity(0.55 * glint), location: 0.78),
                                         .init(color: warm.opacity(0), location: 1)]),
                        startPoint: a, endPoint: b), lineWidth: 1.2)
                }
            }
        }
    }
}

/// Hovir's supporter badge: the icon's blue gradient, its yellow wave, a white heart under it.
struct HeartBadge: View {
    let size: CGFloat

    var body: some View {
        let u = size / 100
        ZStack {
            RoundedRectangle(cornerRadius: 23 * u, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.20, green: 0.52, blue: 0.98), Color(red: 0.05, green: 0.30, blue: 0.85)],
                                     startPoint: .top, endPoint: .bottom))
            // the wave's four bars (wave.svg), small, above the heart
            HStack(alignment: .center, spacing: 5 * u) {
                ForEach([0.27, 0.55, 0.38, 0.19], id: \.self) { h in
                    Capsule().fill(LinearGradient(colors: [Color(red: 1, green: 0.89, blue: 0.36), Color(red: 1, green: 0.78, blue: 0)],
                                                  startPoint: .top, endPoint: .bottom))
                        .frame(width: 9 * u, height: 100 * u * h * 0.62)
                }
            }
            .offset(y: -15 * u)
            Image(systemName: "heart.fill")
                .font(.system(size: 26 * u, weight: .bold))
                .foregroundStyle(.white)
                .offset(y: 26 * u)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
