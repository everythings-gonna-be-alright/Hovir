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
    private var updates: Task<Void, Never>?

    private init() {
        // tips bought elsewhere (another device, Ask to Buy approved later) arrive here: finish them
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result {
                    await t.finish()
                    self?.state = .thanked
                    self?.tipped = true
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
                state = .thanked
                tipped = true
            case .success(.unverified), .pending, .userCancelled:
                state = .ready
            @unknown default:
                state = .ready
            }
        } catch {
            state = .ready
        }
    }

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

    /// The tip's emoji by size, in price order.
    static func emoji(for product: Product) -> String {
        switch product.id {
        case productIDs[0]: "☕️"
        case productIDs[1]: "🍰"
        default: "🎁"
        }
    }
}

/// Settings section: three tip buttons with their local prices, a thank-you once one goes through.
struct TipJarSection: View {
    /// a flat card of its own (Hovir Settings' main page), not a Form section
    var card = false
    @ObservedObject private var jar = TipJar.shared

    var body: some View {
        // not offered at all when the App Store has no tips to sell right now (offline, or not set up yet):
        // no dead section
        Group { if jar.state != .unavailable || Self.demo { section } }
            .task { await jar.load() }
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

    /// The tips as drawn: the store's products, or the demo's prices.
    private var tips: [(id: String, emoji: String, price: String, label: String, product: Product?)] {
        if Self.demo {
            return [("☕️", "$0.99"), ("🍰", "$4.99"), ("🎁", "$49.99")].map { ($0.0, $0.0, $0.1, $0.1, nil) }
        }
        return jar.products.map { ($0.id, TipJar.emoji(for: $0), $0.displayPrice, "\($0.displayName), \($0.displayPrice)", $0) }
    }

    /// A plain row like the rest of Settings, set apart by its heart and a few sparkles: the pitch and the
    /// three tips. Once this person has tipped: thanks, the heart badge, and the tips to give again.
    private var section: some View {
        let sparkles = !jar.tipped
        let ink: Color = .primary
        let soft: Color = .secondary
        let content = VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    // a supporter gets Hovir's heart badge, and thanks in place of the pitch
                    if jar.tipped {
                        HeartBadge(size: 42)
                    } else {
                        // Settings' icon style, larger: a white heart on a pink circle (never a square tile)
                        Image(systemName: "heart.fill")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(SettingsTint.pink.gradient, in: .circle)
                            .symbolEffect(.breathe.pulse, options: .repeat(.periodic(delay: 2.5)))
                    }
                    Text(jar.tipped ? "Thank you for supporting Hovir!" : "Support Hovir")
                        .font(jar.tipped ? .headline : .title3.weight(.bold))
                        .foregroundStyle(ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.trailing, sparkles ? 64 : 0)   // the stars' corner
                Text(jar.tipped ? "Your tip keeps it free, private and growing."
                                : "Hovir is free, with no ads and no account. If it helps you, a tip keeps it going. Tips are optional and don't unlock anything.")
                    .font(.footnote)
                    .foregroundStyle(soft)
                    .fixedSize(horizontal: false, vertical: true)
                if jar.state == .loading && !Self.demo {
                    HStack { ProgressView().tint(ink); Text("Loading…").foregroundStyle(soft) }
                } else {
                    HStack(spacing: Space.s) {
                        ForEach(tips, id: \.id) { tip in
                            Button {
                                if let product = tip.product { Task { await jar.buy(product) } }
                            } label: {
                                VStack(spacing: 2) {
                                    if jar.state == .purchasing(tip.id) {
                                        ProgressView().tint(ink).frame(height: 28)
                                    } else {
                                        Text(tip.emoji).font(.system(size: 24))
                                    }
                                    Text(tip.price).font(.footnote.weight(.semibold))
                                }
                                .foregroundStyle(ink)
                                .frame(maxWidth: .infinity, minHeight: 64)
                                .tipTile()
                                .contentShape(.rect)
                            }
                            .buttonStyle(PressableStyle())
                            .disabled(!Self.demo && jar.state != .ready)
                            .accessibilityLabel(tip.label)
                        }
                    }
                }
            }
            .padding(TipCard.padding)
            .frame(maxWidth: .infinity, alignment: .leading)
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

/// The card's stars: a small cluster drawn by hand in its free top corner, beside the title. Four-pointed stars with
/// drawn-in sides, a white-hot middle going to the app's gold, each with a soft glow of its own; a few specks of
/// dust; under them a faint warm light on the glass. Each star twinkles slowly on a rhythm of its own (size,
/// brightness, a slight turn), and every few seconds one of them, in turn, catches the light: it swells and two
/// thin rays cross it, then it settles. Still with Reduce Motion; paused off screen. Was one SF Symbol ("sparkles")
/// breathing, which read as a placeholder; before that, separate SF stars twinkling.
private struct Sparkles: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var onScreen = true

    /// a star: where (in the cluster's 130 × 84 pt), its radius, its twinkle's period and phase
    private struct Star { let x, y, r, period, phase: Double }
    private static let stars: [Star] = [
        Star(x: 82, y: 38, r: 11, period: 4.2, phase: 0.0),
        Star(x: 108, y: 17, r: 6.5, period: 3.1, phase: 1.7),
        Star(x: 56, y: 17, r: 5, period: 3.7, phase: 3.9),
        Star(x: 112, y: 58, r: 4, period: 2.9, phase: 2.4),
        Star(x: 38, y: 46, r: 3.2, period: 3.4, phase: 5.1),
    ]
    /// specks of dust: (x, y, radius)
    private static let dust: [(Double, Double, Double)] = [
        (68, 64, 1.3), (96, 74, 1.0), (24, 22, 1.1), (122, 36, 1.2), (44, 72, 0.9), (88, 6, 1.0),
    ]
    static let size = CGSize(width: 130, height: 84)
    /// one star catches the light every `glintEvery` seconds, for `glintFor`
    private static let glintEvery = 3.2, glintFor = 0.9

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion || !onScreen)) { timeline in
            let t = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in draw(&context, t: t) }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(alignment: .topTrailing) {
            // a faint warm light on the glass, from the stars' corner
            RadialGradient(colors: [Color.accent.opacity(0.22), Color.accent.opacity(0.07), .clear],
                           center: .center, startRadius: 0, endRadius: 120)
                .frame(width: 240, height: 240)
                .offset(x: 120 - 82 - 2, y: -(120 - 38))   // centred on the largest star
        }
        .padding(.top, TipCard.padding - 14)
        .padding(.trailing, 2)
        .onScrollVisibilityChange(threshold: 0.05) { onScreen = $0 }
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
            let star = Self.star(r: r).applying(CGAffineTransform(rotationAngle: turn.radians))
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
                    let b = CGPoint(x: s.x + (horizontal ? len : 0), y: s.y + (horizontal ? 0 : len))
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

    /// a four-pointed star of radius r around (0, 0), its sides drawn in toward the middle
    private static func star(r: Double) -> Path {
        var p = Path()
        let c = r * 0.13   // how close to the middle the sides bend: smaller, slimmer points
        p.move(to: CGPoint(x: 0, y: -r))
        p.addQuadCurve(to: CGPoint(x: r, y: 0), control: CGPoint(x: c, y: -c))
        p.addQuadCurve(to: CGPoint(x: 0, y: r), control: CGPoint(x: c, y: c))
        p.addQuadCurve(to: CGPoint(x: -r, y: 0), control: CGPoint(x: -c, y: c))
        p.addQuadCurve(to: CGPoint(x: 0, y: -r), control: CGPoint(x: -c, y: -c))
        p.closeSubpath()
        return p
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
