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
    private var updates: Task<Void, Never>?

    private init() {
        // tips bought elsewhere (another device, Ask to Buy approved later) arrive here: finish them
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result {
                    await t.finish()
                    self?.state = .thanked
                }
            }
        }
    }

    func load() async {
        guard products.isEmpty else { return }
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
            case .success(.unverified), .pending, .userCancelled:
                state = .ready
            @unknown default:
                state = .ready
            }
        } catch {
            state = .ready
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
    @ObservedObject private var jar = TipJar.shared

    var body: some View {
        Section {
            switch jar.state {
            case .loading:
                HStack { ProgressView(); Text("Loading…").foregroundStyle(.secondary) }
            case .unavailable:
                Text("Tips aren't available right now.").foregroundStyle(.secondary)
            case .thanked:
                Label("Thank you for supporting Hovir!", systemImage: "heart.fill")
                    .foregroundStyle(Color.live)
            case .ready, .purchasing:
                HStack(spacing: Space.s) {
                    ForEach(jar.products, id: \.id) { product in
                        Button {
                            Task { await jar.buy(product) }
                        } label: {
                            VStack(spacing: 2) {
                                if jar.state == .purchasing(product.id) {
                                    ProgressView().frame(height: 28)
                                } else {
                                    Text(TipJar.emoji(for: product)).font(.system(size: 24))
                                }
                                Text(product.displayPrice).font(.footnote.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity, minHeight: 60)
                            .background(Color.brandSoft.opacity(0.6), in: .rect(cornerRadius: Radius.chip))
                        }
                        .buttonStyle(.plain)
                        .disabled(jar.state != .ready)
                        .accessibilityLabel("\(product.displayName), \(product.displayPrice)")
                    }
                }
                .padding(.vertical, Space.xs)
            }
        } header: {
            Text("Support Hovir")
        } footer: {
            Text("Hovir is free, with no ads and no account. If it helps you, a tip keeps it going. Tips are optional and don't unlock anything.")
        }
        .task { await jar.load() }
    }
}
