import SwiftUI
import UIKit

// Liquid Glass on iOS 26+, materials / bordered styles before it. One place for the fallbacks
// keeps the views free of #available noise.

extension View {
    @ViewBuilder
    func glass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26, *) {
            self.glassEffect(Self.makeGlass(tint: tint, interactive: interactive), in: shape)
        } else if let tint {
            self.background(tint.gradient, in: shape)
        } else {
            self.background(.regularMaterial, in: shape)
        }
    }

    @available(iOS 26, *)
    private static func makeGlass(tint: Color?, interactive: Bool) -> Glass {
        var g = Glass.regular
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

    /// Behind tall floating controls (more than the system's soft edge reaches): what scrolls under them is
    /// blurred and dimmed, coming in from clear `fade` points above their top, so the text never runs sharp
    /// behind a waveform or a button.
    func scrollBackdrop(fade: CGFloat = 48) -> some View {
        background {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color(uiColor: .systemBackground).opacity(0.35))
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: fade)
                        Color.black
                    }
                }
                .padding(.top, -fade)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
        }
    }

    /// iOS 26: a firmer edge (content fades out fully under the bar), for big text under small buttons.
    @ViewBuilder
    func hardScrollEdge(_ edge: Edge.Set) -> some View {
        if #available(iOS 26, *) { self.scrollEdgeEffectStyle(.hard, for: edge) } else { self }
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
