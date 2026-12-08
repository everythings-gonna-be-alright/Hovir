import CoreGraphics
import Foundation

/// After a system keyboard (Apple's), iOS keeps a band of its area above a third-party keyboard, outside the
/// keyboard's window, where nothing of ours can be seen or measured. The full keyboard takes it back by asking for
/// that much less height and drawing its strip up into the band (`KeyboardModel.topCompensation`).
///
/// Once Apple's keyboard was up in a field, the band stays there for every keyboard after it, the other Hovir
/// keyboard too. Back in a field a Hovir keyboard just left (`afterSwitch`), the band is there if it was above that
/// one, or if something was up in between (not the other Hovir keyboard a moment ago): the two write down where,
/// when and with or without the band they go (separate processes: in the App Group). Elsewhere
/// it is read from the first height iOS gives us on the way to ours: the keyboard shown before. That height says
/// nothing back in a field: from the second switch on, iOS starts us at our own last height there. Measured on an iPhone 17 Pro: Apple's keyboard 294 or 277 pt (a band); Hovir's other keyboard 257, or 240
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

    /// The Hovir keyboard that went last: which one, from which field, when, and whether the band was above it.
    struct Departure: Equatable {
        let keyboard: String
        let document: UUID?
        let time: TimeInterval
        let band: Bool

        /// "time document keyboard band", as kept between the keyboards
        var text: String { "\(time) \(document?.uuidString ?? "-") \(keyboard) \(band ? 1 : 0)" }
        init(keyboard: String, document: UUID?, time: TimeInterval, band: Bool = false) {
            self.keyboard = keyboard; self.document = document; self.time = time; self.band = band
        }
        init?(text: String) {
            let parts = text.split(separator: " ")
            guard parts.count == 4, let time = TimeInterval(parts[0]) else { return nil }
            self.init(keyboard: String(parts[2]), document: UUID(uuidString: String(parts[1])), time: time,
                      band: parts[3] == "1")
        }
    }

    /// From one Hovir keyboard to the other: 0.10 to 0.17 s between one going and the other appearing (iPhone 16 Pro);
    /// through Apple's keyboard, as long as that was up (a look and a tap at least)
    static let otherHovirGap: TimeInterval = 1
    /// the same keyboard back sooner than this: shown again without a switch, nothing was up in between
    static let sameKeyboardGap: TimeInterval = 0.3

    /// A switch within one field: whether the band is there (nil: not back in the field a Hovir keyboard left last,
    /// `expected(interim:…)` decides). processStart: when this keyboard's process started; one started after the
    /// last departure was launched for this switch, and is counted from then (its own start takes a second).
    static func afterSwitch(keyboard: String, document: UUID?, now: TimeInterval, processStart: TimeInterval,
                            last: Departure?) -> Bool? {
        guard let document, let last, last.document == document else { return nil }
        if last.band { return true }  // Apple's keyboard was up in this field: its band stays
        let gap = (processStart > last.time ? processStart : now) - last.time
        return gap >= (last.keyboard == keyboard ? sameKeyboardGap : otherHovirGap)
    }
}
