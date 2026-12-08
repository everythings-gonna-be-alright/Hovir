import CoreGraphics

/// After a system keyboard (Apple's), iOS keeps a band of its area above a third-party keyboard, outside the
/// keyboard's window, where nothing of ours can be seen or measured. The full keyboard takes it back by asking for
/// that much less height and drawing its strip up into the band (`KeyboardModel.topCompensation`).
///
/// Whether the band is there is read from the first height iOS gives us on the way to ours: the keyboard shown
/// before. Measured on an iPhone 17 Pro: Apple's keyboard 294 or 277 pt (a band); Hovir's other keyboard 257, or 240
/// when it had shrunk (no band); iOS's default 216 when ours is the field's first keyboard (no band). It used to be
/// guessed from "back in the same text field": Hovir English and Hovir Українська are separate keyboards, so a switch
/// between them in one field shrank one with no band above it, and its strip came out cut at the top.
enum KeyboardBand {
    /// the band's height
    static let height: CGFloat = 17
    /// iOS's own default keyboard height, the first one it gives the field's first keyboard
    static let freshHeight: CGFloat = 216

    /// - interim: the first height iOS gives us (under 500 pt: the full screen comes first)
    /// - fullHeight: the full keyboard's height, unshrunk
    /// - lastSettled: the height this keyboard last settled at (iOS reuses it: the emoji page, its search)
    static func expected(interim: CGFloat, fullHeight: CGFloat, lastSettled: CGFloat, full: Bool, landscape: Bool) -> Bool {
        guard full, !landscape else { return false }   // landscape: iOS adds no band there (measured)
        let near = { (a: CGFloat, b: CGFloat) in abs(a - b) < 0.5 }
        let hovir = near(interim, fullHeight) || near(interim, fullHeight - height) || near(interim, lastSettled)
        return !hovir && !near(interim, freshHeight)
    }
}
