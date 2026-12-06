import SwiftUI
import UIKit

/// The large screens (iPhone Duo's inner screen, unfolded): the app keeps a column of readable width instead of
/// lines running across the whole screen, and keeps it off the fold (iOS 27.1's division regions: where the
/// layout should split in two). On a phone-sized screen nothing changes.
enum ReadableLayout {
    /// About a phone's width plus a little: the conversation, History and the player read as on the phone.
    static let maxWidth: CGFloat = 600

    struct Margins: Equatable {
        var leading: CGFloat = 0
        var trailing: CGFloat = 0
    }

    /// The column's margins in a container `width` wide. `divisions`: active fold regions in the container's
    /// coordinates, margins included. A fold running down (taller than wide) that the centred column would cross
    /// puts the column on its larger side; one running across leaves it: text scrolls past it.
    static func margins(width: CGFloat, divisions: [CGRect], maxWidth: CGFloat = maxWidth) -> Margins {
        var lo: CGFloat = 0, hi = width
        let column = centred(lo, hi, maxWidth)
        if let fold = divisions.first(where: { $0.height > $0.width && $0.maxX > column.lo && $0.minX < column.hi }) {
            let left = max(0, fold.minX), right = min(width, fold.maxX)
            if left >= width - right { hi = left } else { lo = right }
        }
        let c = centred(lo, hi, maxWidth)
        return Margins(leading: c.lo, trailing: width - c.hi)
    }

    private static func centred(_ lo: CGFloat, _ hi: CGFloat, _ maxWidth: CGFloat) -> (lo: CGFloat, hi: CGFloat) {
        let extra = max(0, (hi - lo) - maxWidth) / 2
        return (lo + extra, hi - extra)
    }

    #if DEBUG
    /// HOVIR_FAKE_FOLD=1: a fold down the middle of the screen, in screen coordinates (the simulator can't unfold
    /// iPhone Duo without Simulator.app: try the layout on an iPad simulator)
    static var fakeFold: CGRect? {
        guard ProcessInfo.processInfo.environment["HOVIR_FAKE_FOLD"] != nil,
              let screen = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.screen }).first else { return nil }
        return CGRect(x: screen.bounds.midX - 14, y: -5000, width: 28, height: 10_000)
    }
    #endif

    /// Phones (and iPhone Duo's cover screen) stay in portrait, as the app was designed; a screen whose shorter
    /// side is a small tablet's turns with the device.
    static func orientations(screen: CGSize) -> UIInterfaceOrientationMask {
        min(screen.width, screen.height) >= 600 ? .allButUpsideDown : .portrait
    }
}

/// Keeps a view's content in the readable column (`ReadableLayout`). Scroll views and lists get content margins
/// (they still scroll from the screen's edges); anything else, padding.
struct ReadableColumn: ViewModifier {
    var scroll: Bool
    var maxWidth: CGFloat
    @State private var margins = ReadableLayout.Margins()

    func body(content: Content) -> some View {
        Group {
            if scroll {
                // nothing to add (a phone): the system's own margins (a 0 would take away a Form's inset)
                content
                    .contentMargins(.leading, margins.leading > 0 ? margins.leading : nil, for: .scrollContent)
                    .contentMargins(.trailing, margins.trailing > 0 ? margins.trailing : nil, for: .scrollContent)
            } else {
                content.padding(.leading, margins.leading).padding(.trailing, margins.trailing)
            }
        }
        .onGeometryChange(for: ReadableLayout.Margins.self) { proxy in
            ReadableLayout.margins(width: proxy.size.width, divisions: Self.divisions(proxy), maxWidth: maxWidth)
        } action: { margins = $0 }
    }

    private static func divisions(_ proxy: GeometryProxy) -> [CGRect] {
        if #available(iOS 27.1, *) {
            let folds = proxy.reservedRegions(kind: .division).filter(\.isActive).map(\.frame)
            if !folds.isEmpty { return folds }
        }
        #if DEBUG
        if let fold = ReadableLayout.fakeFold { return [fold.offsetBy(dx: -proxy.frame(in: .global).minX, dy: 0)] }
        #endif
        return []
    }
}

extension View {
    /// The content in a column of readable width, off the fold, on large screens (iPhone Duo unfolded).
    func readableColumn(scroll: Bool = true, maxWidth: CGFloat = ReadableLayout.maxWidth) -> some View {
        modifier(ReadableColumn(scroll: scroll, maxWidth: maxWidth))
    }
}

#if DEBUG
/// HOVIR_FAKE_FOLD: the pretend fold drawn in orange, so a screenshot shows what keeps off it.
struct FakeFoldMark: ViewModifier {
    func body(content: Content) -> some View {
        content.overlay {
            if let fold = ReadableLayout.fakeFold {
                GeometryReader { g in
                    Rectangle().fill(.orange.opacity(0.35))
                        .frame(width: fold.width)
                        .position(x: fold.midX - g.frame(in: .global).minX, y: g.size.height / 2)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
        }
    }
}
#endif
