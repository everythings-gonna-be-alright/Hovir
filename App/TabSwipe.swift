import SwiftUI
import UIKit

/// Swiping in from the screen's right edge goes to the next tab, from its left edge to the one before (the tabs'
/// own slide follows). From the edges only: across the screen, swipes belong to History's rows (their actions) and
/// the chips' row; and the left edge stays Back while a page is open on a tab, or a sheet is up.
struct TabSwipe: UIViewRepresentable {
    /// -1: the tab before, 1: the next
    let go: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(go: go) }

    func makeUIView(context: Context) -> UIView {
        let v = Anchor()
        v.isUserInteractionEnabled = false
        v.coordinator = context.coordinator
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) { context.coordinator.go = go }

    /// adds the swipes to the window once it's in one
    final class Anchor: UIView {
        weak var coordinator: Coordinator?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window, let coordinator { coordinator.install(in: window) }
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var go: (Int) -> Void
        private weak var window: UIWindow?
        init(go: @escaping (Int) -> Void) { self.go = go }

        func install(in window: UIWindow) {
            guard self.window !== window else { return }
            self.window = window
            for edge in [UIRectEdge.left, .right] {
                let pan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(swiped))
                pan.edges = edge
                pan.delegate = self
                window.addGestureRecognizer(pan)
            }
        }

        @objc private func swiped(_ pan: UIScreenEdgePanGestureRecognizer) {
            guard pan.state == .ended, let view = pan.view else { return }
            let dx = pan.translation(in: view).x, vx = pan.velocity(in: view).x
            // far enough, or flicked
            if pan.edges == .right, dx < -60 || vx < -400 { go(1) }
            if pan.edges == .left, dx > 60 || vx > 400 { go(-1) }
        }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let root = window?.rootViewController else { return false }
            // a sheet or the tour is up: not the tabs'
            if root.presentedViewController != nil { return false }
            // a page open on the tab: the left edge is Back
            if (g as? UIScreenEdgePanGestureRecognizer)?.edges == .left, Self.pushed(in: root) { return false }
            return true
        }

        /// Only touches that start at the very edge: any other is never looked at, so nothing else waits on these.
        /// (Made to wait for them, every hold and scroll in the app could hang on a touch away from the edges.)
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let window, let pan = g as? UIScreenEdgePanGestureRecognizer else { return false }
            let x = touch.location(in: window).x
            return pan.edges == .left ? x < 24 : x > window.bounds.width - 24
        }

        /// a navigation stack in view with a page pushed on it
        private static func pushed(in vc: UIViewController) -> Bool {
            if let nav = vc as? UINavigationController, nav.viewIfLoaded?.window != nil, nav.viewControllers.count > 1 {
                return true
            }
            return vc.children.contains { $0.viewIfLoaded?.window != nil && pushed(in: $0) }
        }
    }
}
