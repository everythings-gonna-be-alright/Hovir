import SwiftUI
import UIKit

// Liquid Glass on iOS 26+, materials / bordered styles before it. One place for the fallbacks
// keeps the views free of #available noise.

extension View {
    @ViewBuilder
    /// `clear`: the more transparent glass (iOS 26's `.clear` over a thin blur; a thin material before), for
    /// controls over content that should show through them, softened, like the player's dock over the text.
    func glass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false, clear: Bool = false) -> some View {
        if #available(iOS 26, *) {
            if clear {
                // clear glass alone barely softens what's behind; a thin blur under it does, still see-through
                self.background { shape.fill(.ultraThinMaterial).opacity(0.75) }
                    .glassEffect(Self.makeGlass(tint: tint, interactive: interactive, clear: true), in: shape)
            } else {
                self.glassEffect(Self.makeGlass(tint: tint, interactive: interactive, clear: false), in: shape)
            }
        } else if let tint {
            self.background(tint.gradient, in: shape)
        } else if clear {
            self.background(.ultraThinMaterial, in: shape)
        } else {
            self.background(.regularMaterial, in: shape)
        }
    }

    @available(iOS 26, *)
    private static func makeGlass(tint: Color?, interactive: Bool, clear: Bool) -> Glass {
        var g = clear ? Glass.clear : Glass.regular
        if let tint { g = g.tint(tint) }
        return interactive ? g.interactive() : g
    }

    @ViewBuilder
    func glassButtonStyle(prominent: Bool = false) -> some View {
        if #available(iOS 26, *) {
            if prominent { self.buttonStyle(.glassProminent) } else { self.buttonStyle(.glass) }
        } else {
            if prominent { self.buttonStyle(.borderedProminent) } else { self.buttonStyle(.bordered) }
        }
    }

    /// Lets glass shapes inside one GlassGroup morph into each other when they appear/disappear.
    @ViewBuilder
    func glassID(_ id: String, in namespace: Namespace.ID) -> some View {
        if #available(iOS 26, *) { self.glassEffectID(id, in: namespace) } else { self }
    }

    /// Floating controls at the bottom of a scroll view. iOS 26: a safe-area *bar*, so the system's scroll edge
    /// effect blurs the content under it (legible controls, no solid background); before: a plain inset.
    @ViewBuilder
    func bottomBar<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        if #available(iOS 26, *) {
            self.safeAreaBar(edge: .bottom, spacing: 0, content: content)
        } else {
            self.safeAreaInset(edge: .bottom, spacing: 0) { content().background(.bar) }
        }
    }

    /// iOS 26: content scrolling under floating controls fades softly at that edge (the system's scroll edge
    /// effect), so the controls stay legible without a solid bar behind them.
    @ViewBuilder
    func softScrollEdge(_ edge: Edge.Set) -> some View {
        if #available(iOS 26, *) { self.scrollEdgeEffectStyle(.soft, for: edge) } else { self }
    }

    /// iOS 26: no scroll edge effect at that edge: the content runs on under the controls as it is (their glass
    /// shows it through), for views that fade it themselves (`fadingEdges`).
    @ViewBuilder
    func noScrollEdge(_ edge: Edge.Set) -> some View {
        if #available(iOS 26, *) { self.scrollEdgeEffectHidden(true, for: edge) } else { self }
    }

    /// iOS 26.1+ tab-bar accessory (the mini-player slot); nothing on earlier systems.
    @ViewBuilder
    func bottomAccessory<C: View>(isEnabled: Bool, @ViewBuilder _ content: () -> C) -> some View {
        if #available(iOS 26.1, *) {
            self.tabViewBottomAccessory(isEnabled: isEnabled, content: content)
        } else {
            self
        }
    }
}

/// GlassEffectContainer where it exists (glass shapes blend and morph together), a plain group before.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// A scroll view's text fading through a gradient at its edges, no blur. At the bottom the fade straddles its
/// lower edge, `reach` points into the controls' inset, down to a faint trace (`under`) that runs on under the
/// controls: the Liquid Glass buttons still have something behind them to bend, but no sharp words. At the top
/// it fades fully, only once scrolled (at rest the first line sits right there). Keep the content's bottom
/// padding at `fade - reach` or more, so at the end the last words are clear of it.
struct FadingEdges: ViewModifier {
    var fade: CGFloat = 48
    var reach: CGFloat = 28
    var under: Double = 0.15
    /// set: under the controls the trace fades on from `under` to this over `underFade` points, then stays
    var underEnd: Double? = nil
    var underFade: CGFloat = 260
    @State private var scrolled = false

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 4 } action: { _, down in scrolled = down }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [scrolled ? .clear : .black, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: 40)   // long enough that a half-cut line above is only a trace
                    Color.black
                    LinearGradient(colors: [.black, .black.opacity(under)], startPoint: .top, endPoint: .bottom)
                        .frame(height: fade)
                }
                .padding(.bottom, -reach)
                // the trace under the controls, down past the screen's bottom
                .overlay(alignment: .bottom) {
                    VStack(spacing: 0) {
                        if let underEnd {
                            LinearGradient(colors: [.black.opacity(under), .black.opacity(underEnd)],
                                           startPoint: .top, endPoint: .bottom)
                                .frame(height: underFade)
                        }
                        Color.black.opacity(underEnd ?? under)
                    }
                    .frame(height: 1000).offset(y: 1000 + reach)
                }
            }
    }
}

extension View {
    func fadingEdges(fade: CGFloat = 48, reach: CGFloat = 28, under: Double = 0.15, underEnd: Double? = nil) -> some View {
        modifier(FadingEdges(fade: fade, reach: reach, under: under, underEnd: underEnd))
    }
}

/// Inside a vertical scroll view: the part of a view below `edge` (a height in the scroll view's visible area, e.g.
/// its bottom, where floating controls start) blurred by `radius`, the rest sharp, crossfading over `blend` above it. A blur of a chosen strength:
/// iOS's materials only blur all the way (and paused UIKit blur animations no longer stop part way). Worked out
/// as it's drawn (visualEffect), so scrolling doesn't redo the view.
struct BlurredBelow: ViewModifier {
    var edge: CGFloat
    var radius: CGFloat
    /// how far above the edge the sharp text fades into the blurred (no hard line between them)
    var blend: CGFloat = 40
    private static let far: CGFloat = 100_000

    func body(content: Content) -> some View {
        content
            // sharp above the edge: a mask reaching far up, its bottom at the edge (one only as tall as the view
            // hid short paragraphs higher up entirely)
            .mask(alignment: .top) {
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: blend)
                }
                .frame(width: Self.far, height: Self.far)
                .visualEffect { [edge] c, proxy in
                    c.offset(y: edge - proxy.frame(in: .scrollView(axis: .vertical)).minY - Self.far)
                }
            }
            // blurred below it (a copy, not touched or read out)
            .overlay {
                content
                    .blur(radius: radius)
                    .mask(alignment: .top) {
                        VStack(spacing: 0) {
                            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: blend)
                            Rectangle()
                        }
                        .frame(width: Self.far, height: Self.far)
                        .visualEffect { [edge, blend] c, proxy in
                            c.offset(y: edge - proxy.frame(in: .scrollView(axis: .vertical)).minY - blend)
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

extension View {
    func blurredBelow(_ edge: CGFloat, radius: CGFloat) -> some View { modifier(BlurredBelow(edge: edge, radius: radius)) }
}
