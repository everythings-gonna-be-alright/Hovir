import SwiftUI
import UIKit

/// One button behind a History card, shown by swiping it aside.
struct CardAction: Identifiable {
    let symbol: String
    /// its name (a catalog key), under the symbol and for VoiceOver
    let title: String
    let tint: Color
    let run: () -> Void
    var id: String { title }
}

/// History's swipe on a card, drawn by Hovir rather than the system: the buttons it uncovers are as tall as the card
/// and shaped like it (the system's are small circles, and can't be sized). Delete on the right, Listen, Up Next and
/// Copy on the left, as before; swiped past half the card, the first button's action (Delete; Listen), as the
/// system's full swipe. A horizontal pan in UIKit that only begins sideways, so the list scrolls as before. One card
/// open at a time; a tap on an open card, or scrolling, closes it.
struct CardSwipe: ViewModifier {
    enum Side: Equatable { case leading, trailing }
    enum Outcome: Equatable { case closed, open(CGFloat), full(Side) }

    /// a button's width, and the room between the card and its buttons
    static let tile: CGFloat = 76
    static let gap: CGFloat = 8
    static func openWidth(_ n: Int) -> CGFloat { n == 0 ? 0 : CGFloat(n) * (tile + gap) }

    /// Where the card goes when the finger lifts: offset < 0 is swiped left (the trailing buttons).
    static func settle(offset: CGFloat, velocity: CGFloat, width: CGFloat, leadingOpen: CGFloat, trailingOpen: CGFloat,
                       fullLeading: Bool, fullTrailing: Bool) -> Outcome {
        if offset < 0 {
            guard trailingOpen > 0 else { return .closed }
            if fullTrailing && -offset > width * 0.5 { return .full(.trailing) }
            if velocity > 300 { return .closed }
            return velocity < -300 || -offset > trailingOpen / 2 ? .open(-trailingOpen) : .closed
        }
        if offset > 0 {
            guard leadingOpen > 0 else { return .closed }
            if fullLeading && offset > width * 0.5 { return .full(.leading) }
            if velocity < -300 { return .closed }
            return velocity > 300 || offset > leadingOpen / 2 ? .open(leadingOpen) : .closed
        }
        return .closed
    }

    /// Past `limit` (the buttons' end, or 0 for a side with none), the card gives way more slowly.
    static func resisted(_ x: CGFloat, limit: CGFloat) -> CGFloat {
        let within = x < 0 ? x >= limit : x <= limit
        return within ? x : limit + (x - limit) * 0.3
    }

    let id: UUID
    @Binding var openID: UUID?
    var enabled = true
    let leading: [CardAction]
    let trailing: [CardAction]
    var fullLeading = true
    var fullTrailing = true
    /// Debug builds: the card HOVIR_HISTORY_SWIPE swipes
    var debugTarget = false

    @State private var offset: CGFloat = 0
    @State private var start: CGFloat?
    @State private var width: CGFloat = 0
    /// dragged past half the card: lifting does the first button's action (its button takes all the room)
    @State private var armed = false

    func body(content: Content) -> some View {
        content
            // open: a tap on the card closes it (rather than opening the entry)
            .overlay { if offset != 0 { Color.clear.contentShape(.rect).onTapGesture { close() } } }
            .offset(x: offset)
            .background { buttons }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .gesture(CardPan(enabled: enabled && !(leading.isEmpty && trailing.isEmpty), changed: dragged, ended: lifted))
            .onChange(of: openID) { _, now in if now != id, offset != 0, start == nil { close() } }
            .onChange(of: enabled) { _, on in if !on { offset = 0 } }
            .sensoryFeedback(.impact(weight: .medium), trigger: armed) { _, now in now }
            #if DEBUG
            .task { await debugSwipe() }
            #endif
            // VoiceOver: the same actions, as the system's swipe gave them
            .accessibilityActions {
                ForEach(leading + trailing) { a in Button(a.title.localized, action: a.run) }
            }
    }

    #if DEBUG
    /// HOVIR_HISTORY_SWIPE=left / right: this card (History's first that isn't a stack) swiped open on its buttons
    /// after 5 s (screenshots)
    private func debugSwipe() async {
        guard debugTarget, let side = ProcessInfo.processInfo.environment["HOVIR_HISTORY_SWIPE"] else { return }
        guard (try? await Task.sleep(for: .seconds(5))) != nil else { return }
        withAnimation(.snappy(duration: 0.3)) { offset = side == "left" ? -trailingOpen : leadingOpen }
    }
    #endif

    // MARK: - the buttons uncovered

    @ViewBuilder private var buttons: some View {
        if offset < 0 {
            // the first (Delete) at the edge, as the system's
            row(trailing.reversed(), reveal: -offset, first: trailing.count - 1)
                .frame(maxWidth: .infinity, alignment: .trailing)
        } else if offset > 0 {
            row(leading, reveal: offset, first: 0)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ actions: [CardAction], reveal: CGFloat, first: Int) -> some View {
        let n = CGFloat(actions.count)
        let room = max(0, reveal - Self.gap)
        let each = max(0, (room - Self.gap * (n - 1)) / n)
        return HStack(spacing: armed ? 0 : Self.gap) {
            ForEach(Array(actions.enumerated()), id: \.element.id) { i, a in
                button(a, width: armed ? (i == first ? room : 0) : each)
            }
        }
    }

    private func button(_ a: CardAction, width: CGFloat) -> some View {
        Button { run(a) } label: {
            VStack(spacing: 4) {
                Image(systemName: a.symbol)
                    .font(.system(size: 20, weight: .semibold))
                Text(a.title.localized)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .opacity(width > 48 ? 1 : 0)
            .frame(width: width)
            .frame(maxHeight: .infinity)
            .background(a.tint, in: RoundedRectangle(cornerRadius: Radius.surface, style: .continuous))
        }
        .buttonStyle(.plain)
        .opacity(width > 1 ? 1 : 0)
        .accessibilityHidden(true)  // given as the card's own actions
    }

    // MARK: - the drag

    private var leadingOpen: CGFloat { Self.openWidth(leading.count) }
    private var trailingOpen: CGFloat { Self.openWidth(trailing.count) }

    private func dragged(_ t: CGFloat) {
        if start == nil { start = offset; openID = id }
        var x = (start ?? 0) + t
        if x < 0 {
            x = trailing.isEmpty ? Self.resisted(x, limit: 0) : (fullTrailing ? x : Self.resisted(x, limit: -trailingOpen))
        } else {
            x = leading.isEmpty ? Self.resisted(x, limit: 0) : (fullLeading ? x : Self.resisted(x, limit: leadingOpen))
        }
        let full = (x < 0 && fullTrailing && !trailing.isEmpty && -x > width * 0.5)
            || (x > 0 && fullLeading && !leading.isEmpty && x > width * 0.5)
        if full != armed { withAnimation(.snappy(duration: 0.2)) { armed = full } }
        offset = x
    }

    private func lifted(_ t: CGFloat, _ velocity: CGFloat) {
        start = nil
        switch Self.settle(offset: offset, velocity: velocity, width: width, leadingOpen: leadingOpen,
                           trailingOpen: trailingOpen, fullLeading: fullLeading, fullTrailing: fullTrailing) {
        case .closed: close()
        case .open(let x): withAnimation(.snappy(duration: 0.3)) { offset = x }
        case .full(let side):
            guard let a = side == .trailing ? trailing.first : leading.first else { close(); return }
            // the card slides on out, then the action (Delete takes the row away; Listen opens the player)
            withAnimation(.snappy(duration: 0.22)) { offset = side == .trailing ? -(width + Self.gap) : width + Self.gap }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                a.run()
                if side == .leading { close() }
            }
        }
    }

    private func run(_ a: CardAction) {
        close()
        a.run()
    }

    private func close() {
        withAnimation(.snappy(duration: 0.3)) { offset = 0; armed = false }
        if openID == id { openID = nil }
    }
}

/// The card's sideways pan: begins only when the finger moves more sideways than up or down, so the list's own
/// scrolling (and the card's tap, and touch-and-hold) work as before.
private struct CardPan: UIGestureRecognizerRepresentable {
    var enabled: Bool
    let changed: (CGFloat) -> Void
    let ended: (CGFloat, CGFloat) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let r = UIPanGestureRecognizer()
        r.delegate = context.coordinator
        return r
    }

    func updateUIGestureRecognizer(_ r: UIPanGestureRecognizer, context: Context) { r.isEnabled = enabled }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let p = g as? UIPanGestureRecognizer else { return true }
            let v = p.velocity(in: p.view)
            return abs(v.x) > abs(v.y) * 1.3
        }
    }

    func handleUIGestureRecognizerAction(_ r: UIPanGestureRecognizer, context: Context) {
        let t = r.translation(in: r.view).x
        switch r.state {
        case .began, .changed: changed(t)
        case .ended: ended(t, r.velocity(in: r.view).x)
        case .cancelled, .failed: ended(t, 0)
        default: break
        }
    }
}
