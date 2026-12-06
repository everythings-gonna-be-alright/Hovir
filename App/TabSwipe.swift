import SwiftUI
import UIKit

/// How far the tab's screen is pulled by a swipe between tabs (`TabSwipe`), already eased: the screen follows the
/// finger, slower the further it goes, and barely at the first and last tabs (nothing beyond them).
final class TabDrag: ObservableObject {
    @Published var dx: CGFloat = 0
}

/// A sideways swipe goes to the tab beside: to the left, the next one; to the right, the one before. The screen
/// follows the finger as it moves; let go far enough (or flicked), the next tab slides in, else it springs back.
/// From anywhere on the screen, except what moves sideways itself: a row that scrolls sideways (History's chips),
/// a slider or switch, and a list's rows (History's swipe actions) away from the screen's edges. Not while a sheet is
/// up or a page is open on the tab (its left edge is Back).
struct TabSwipe: UIViewRepresentable {
    let drag: TabDrag
    /// -1: the tab before, 1: the next; whether there is one
    let can: (Int) -> Bool
    let go: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(drag: drag, can: can, go: go) }

    func makeUIView(context: Context) -> UIView {
        let v = Anchor()
        v.isUserInteractionEnabled = false
        v.coordinator = context.coordinator
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.can = can
        context.coordinator.go = go
    }

    /// adds the swipe to the window once it's in one
    final class Anchor: UIView {
        weak var coordinator: Coordinator?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window, let coordinator { coordinator.install(in: window) }
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let drag: TabDrag
        var can: (Int) -> Bool
        var go: (Int) -> Void
        private weak var window: UIWindow?
        /// within this of the screen's sides, a touch on a row still swipes the tabs
        static let edge: CGFloat = 28

        init(drag: TabDrag, can: @escaping (Int) -> Bool, go: @escaping (Int) -> Void) {
            self.drag = drag
            self.can = can
            self.go = go
        }

        func install(in window: UIWindow) {
            guard self.window !== window else { return }
            self.window = window
            let pan = UIPanGestureRecognizer(target: self, action: #selector(panned))
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            window.addGestureRecognizer(pan)
        }

        @objc private func panned(_ pan: UIPanGestureRecognizer) {
            guard let view = pan.view else { return }
            let dx = pan.translation(in: view).x, vx = pan.velocity(in: view).x
            switch pan.state {
            case .changed:
                // dragging left shows the way to the next tab (1), right the one before (-1)
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { drag.dx = Self.eased(dx, open: can(dx < 0 ? 1 : -1)) }
            case .ended:
                // far enough, or flicked that way (and not flicked back)
                let step = dx < 0 ? 1 : -1
                let far = abs(dx) > 70 && vx * dx >= -40_000
                let flick = abs(vx) > 450 && vx * dx > 0
                if (far || flick) && can(step) {
                    var t = Transaction(); t.disablesAnimations = true
                    withTransaction(t) { drag.dx = 0 }
                    UISelectionFeedbackGenerator().selectionChanged()
                    go(step)
                } else {
                    settle()
                }
            case .cancelled, .failed:
                settle()
            default:
                break
            }
        }

        private func settle() {
            withAnimation(.spring(duration: 0.35, bounce: 0.25)) { drag.dx = 0 }
        }

        /// The finger's travel, eased: nearly one to one at first, then slower and slower (at most `limit`); at the
        /// first or last tab, much less, as there's nothing that way.
        static func eased(_ x: CGFloat, open: Bool) -> CGFloat {
            let limit: CGFloat = open ? 110 : 36
            let k: CGFloat = open ? 0.9 : 0.5
            let m = abs(x) * k
            return (x < 0 ? -1 : 1) * limit * m / (m + limit)
        }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer, let root = window?.rootViewController else { return false }
            // a sheet or the tour is up, or a page is open on the tab: not the tabs'
            if root.presentedViewController != nil || Self.pushed(in: root) { return false }
            // sideways, clearly: a scroll up or down stays a scroll
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y) * 1.3
        }

        /// Touches on what moves sideways itself are left to it (except a row's, near the screen's sides).
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let window else { return false }
            let x = touch.location(in: window).x
            let atEdge = x < Self.edge || x > window.bounds.width - Self.edge
            var v = touch.view
            while let view = v, view !== window {
                if view is UISlider || view is UISwitch { return false }
                if let scroll = view as? UIScrollView, scroll.contentSize.width > scroll.bounds.width + 1 { return atEdge }
                if view is UICollectionViewCell || view is UITableViewCell { return atEdge }
                v = view.superview
            }
            return true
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
