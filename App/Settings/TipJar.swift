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
        if ProcessInfo.processInfo.environment["HOVIR_TIPPED"] != nil { tipped = true; return }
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
    /// a glass card of its own (Hovir Settings' main page), not a Form section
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
                        // Settings' glyph style, larger: a hierarchical heart on a soft round wash (no tile)
                        Image(systemName: "heart.fill")
                            .font(.system(size: 20, weight: .bold))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(Color.live)
                            .frame(width: 42, height: 42)
                            .background {
                                Circle()
                                    .fill(LinearGradient(colors: [Color.live.opacity(0.26), Color.live.opacity(0.10)],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .overlay(Circle().strokeBorder(Color.live.opacity(0.22), lineWidth: 0.5))
                            }
                            .symbolEffect(.breathe.pulse, options: .repeat(.periodic(delay: 2.5)))
                    }
                    Text(jar.tipped ? "Thank you for supporting Hovir!" : "Support Hovir")
                        .font(jar.tipped ? .headline : .title3.weight(.bold))
                        .foregroundStyle(ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.trailing, sparkles ? 44 : 0)   // the sparkles' corner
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
            .background(alignment: .topTrailing) { if sparkles { Sparkles() } }
        return Group {
            if card {
                content.glass(in: .rect(cornerRadius: TipCard.corner, style: .continuous))
            } else {
                Section { content.listRowInsets(EdgeInsets()) }
            }
        }
    }
}

/// The tip card's measures: its corner (iOS 26's grouped list rows) and the padding inside it.
private enum TipCard {
    static let corner: CGFloat = 26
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

/// A few sparkles in the card's top corner, twinkling slowly (still with Reduce Motion).
private struct Sparkles: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            star(size: 22, x: -24, y: 18, delay: 0)
            star(size: 12, x: -62, y: 12, delay: 0.8)
            star(size: 9, x: -16, y: 52, delay: 1.6)
            star(size: 14, x: -96, y: 30, delay: 2.2)
        }
        .frame(width: 120, height: 70, alignment: .topTrailing)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func star(size: CGFloat, x: CGFloat, y: CGFloat, delay: Double) -> some View {
        Image(systemName: "sparkle")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(Color.accent)
            .phaseAnimator(reduceMotion ? [0.7] : [0.35, 0.95]) { view, o in
                view.opacity(o).scaleEffect(0.85 + 0.15 * o)
            } animation: { _ in .easeInOut(duration: 1.4).delay(delay * 0.3) }
            .offset(x: x + size / 2, y: y)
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
