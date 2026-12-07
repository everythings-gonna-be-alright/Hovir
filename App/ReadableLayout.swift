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
    /// Whole points throughout: layout reports sizes that wobble in their last digit (459.3333333333333, then
    /// …37), and margins that followed would lay the view out again each time, forever (the player hung half folded).
    static func margins(width: CGFloat, divisions: [CGRect], maxWidth: CGFloat = maxWidth) -> Margins {
        let width = whole(width)
        var lo: CGFloat = 0, hi = width
        let column = centred(lo, hi, maxWidth)
        // only a fold whose middle runs through the column (a pane reaching into its margin is fine)
        if let fold = divisions.first(where: { $0.height > $0.width && $0.midX > column.lo && $0.midX < column.hi }) {
            let left = max(0, whole(fold.minX)), right = min(width, whole(fold.maxX))
            if left >= width - right { hi = left } else { lo = right }
        }
        let c = centred(lo, hi, maxWidth)
        return Margins(leading: whole(c.lo), trailing: whole(width - c.hi))
    }

    /// A whole point, the layout's noise in the last digits trimmed first (so 306.4999999 and 306.5000001, the
    /// same edge, both come out 307).
    static func whole(_ x: CGFloat) -> CGFloat { ((x * 1000).rounded() / 1000).rounded() }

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
        // =across: a fold across the screen (half open, like a laptop); else one down the middle
        return ProcessInfo.processInfo.environment["HOVIR_FAKE_FOLD"] == "across"
            ? CGRect(x: -5000, y: screen.bounds.midY - 14, width: 10_000, height: 28)
            : CGRect(x: screen.bounds.midX - 14, y: -5000, width: 28, height: 10_000)
    }
    #endif

    /// The active folds over a view, in its coordinates.
    static func divisions(_ proxy: GeometryProxy) -> [CGRect] {
        if #available(iOS 27.1, *) {
            let folds = proxy.reservedRegions(kind: .division).filter(\.isActive).map(\.frame)
            if !folds.isEmpty { return folds }
        }
        #if DEBUG
        if let fold = fakeFold {
            let at = proxy.frame(in: .global).origin
            return [fold.offsetBy(dx: -at.x, dy: -at.y)]
        }
        #endif
        return []
    }

    // MARK: two panes

    /// How a screen splits into two panes: not at all (a phone, or the inner screen upright with no fold), side by
    /// side (a fold down the screen; or the large screen on its side), or one above the other (a fold across:
    /// half open, like a laptop: the content above, the controls below).
    enum Split: Equatable {
        case single
        case sideBySide(lead: CGFloat, gap: CGFloat)
        case stacked(top: CGFloat, gap: CGFloat)
    }

    /// A pane narrower (or shorter) than this isn't worth it: one pane then.
    static let minPane: CGFloat = 260

    /// `share`: the first pane's part of a wide screen with no fold. `stacks`: whether this screen can go one
    /// above the other (a list can't: it scrolls across the fold instead).
    static func split(size: CGSize, divisions: [CGRect], share: CGFloat = 0.5, stacks: Bool = true) -> Split {
        // whole points, as the margins: a wobbling last digit mustn't lay the panes out again
        let size = CGSize(width: whole(size.width), height: whole(size.height))
        for f in divisions {
            let fold = CGRect(x: whole(f.minX), y: whole(f.minY), width: whole(f.width), height: whole(f.height))
            if fold.height > fold.width {   // down the screen
                let lead = max(0, fold.minX), rest = size.width - min(size.width, fold.maxX)
                if lead >= minPane && rest >= minPane { return .sideBySide(lead: lead, gap: fold.maxX - lead) }
            } else if stacks {               // across
                let top = max(0, fold.minY), rest = size.height - min(size.height, fold.maxY)
                if top >= minPane && rest >= minPane * 0.8 { return .stacked(top: top, gap: fold.maxY - top) }
            }
        }
        if size.width >= 900 && size.height >= 480 && size.width > size.height {
            return .sideBySide(lead: (size.width * share).rounded(), gap: 0)
        }
        return .single
    }

    /// Phones (and iPhone Duo's cover screen) stay in portrait, as the app was designed; a screen whose shorter
    /// side is a small tablet's turns with the device.
    static func orientations(screen: CGSize, pad: Bool = false) -> UIInterfaceOrientationMask {
        // an iPad: every way (iPadOS asks it of apps that share the screen: Split View, Stage Manager)
        if pad { return .all }
        return min(screen.width, screen.height) >= 600 ? .allButUpsideDown : .portrait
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
            ReadableLayout.margins(width: proxy.size.width, divisions: ReadableLayout.divisions(proxy), maxWidth: maxWidth)
        } action: { margins = $0 }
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
                    let at = g.frame(in: .global).origin
                    let r = fold.offsetBy(dx: -at.x, dy: -at.y).intersection(CGRect(origin: .zero, size: g.size))
                    Rectangle().fill(.orange.opacity(0.35))
                        .frame(width: r.width, height: r.height)
                        .position(x: r.midX, y: r.midY)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
        }
    }
}
#endif

/// Two panes where the screen splits (`ReadableLayout.split`): `primary` first (left, or above), `secondary` in the
/// other; where it doesn't, `primary` alone, laid out as on the phone. `primary` is told the split, to leave out
/// what the other pane now shows.
struct Panes<Primary: View, Secondary: View>: View {
    var share: CGFloat = 0.5
    var stacks = true
    @ViewBuilder var primary: (ReadableLayout.Split) -> Primary
    @ViewBuilder var secondary: () -> Secondary
    @State private var split = ReadableLayout.Split.single

    var body: some View {
        Group {
            switch split {
            case .single:
                primary(split)
            case let .sideBySide(lead, gap):
                HStack(spacing: gap) {
                    primary(split).frame(width: lead)
                    secondary().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            case let .stacked(top, gap):
                VStack(spacing: gap) {
                    primary(split).frame(height: top)
                    secondary().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: ReadableLayout.Split.self) { proxy in
            ReadableLayout.split(size: proxy.size, divisions: ReadableLayout.divisions(proxy), share: share, stacks: stacks)
        } action: { split = $0 }
    }
}
