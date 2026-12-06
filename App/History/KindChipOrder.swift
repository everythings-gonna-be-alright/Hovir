import CoreGraphics
import Foundation

/// The order of History's kind chips after All, as the user arranged them (a long tap picks a chip up, dropped on
/// another it takes that place), saved by name.
enum KindChipOrder {
    static let standard: [Dictation.Kind] = [.article, .keyboard, .conversation, .voiceNote]

    private static func name(_ k: Dictation.Kind) -> String {
        switch k {
        case .article: "article"
        case .keyboard: "keyboard"
        case .conversation: "conversation"
        case .voiceNote: "voiceNote"
        }
    }

    /// a dragged chip's kind, from its name (nil: something else was dropped, a group chip)
    static func kind(named n: String) -> Dictation.Kind? { standard.first { name($0) == n } }

    static func encode(_ order: [Dictation.Kind]) -> String { order.map(name).joined(separator: ",") }

    /// The saved order; kinds it doesn't name join at the end, in their standard order; unknown names are dropped.
    static func decode(_ saved: String) -> [Dictation.Kind] {
        var out: [Dictation.Kind] = []
        for n in saved.split(separator: ",") {
            if let k = standard.first(where: { name($0) == n }), !out.contains(k) { out.append(k) }
        }
        return out + standard.filter { !out.contains($0) }
    }

    /// `kind` dropped onto `target`: it takes the target's place.
    static func move(_ kind: Dictation.Kind, to target: Dictation.Kind, in order: [Dictation.Kind]) -> [Dictation.Kind] {
        guard kind != target, let from = order.firstIndex(of: kind), let to = order.firstIndex(of: target) else { return order }
        var out = order
        out.remove(at: from)
        out.insert(kind, at: to)
        return out
    }

    /// Held and slid sideways to `x`: `kind` passes each neighbour whose middle (`mids`, where they are laid out
    /// now) the finger has crossed.
    static func dragged(_ kind: Dictation.Kind, to x: CGFloat, mids: [Dictation.Kind: CGFloat],
                        in order: [Dictation.Kind]) -> [Dictation.Kind] {
        var out = order
        guard var i = out.firstIndex(of: kind) else { return order }
        while i + 1 < out.count, let m = mids[out[i + 1]], x > m { out.swapAt(i, i + 1); i += 1 }
        while i > 0, let m = mids[out[i - 1]], x < m { out.swapAt(i, i - 1); i -= 1 }
        return out
    }

    /// Each chip's middle with the chips in `order`, from their widths, the row starting at `start`.
    static func middles(_ order: [Dictation.Kind], widths: [Dictation.Kind: CGFloat], start: CGFloat,
                        spacing: CGFloat) -> [Dictation.Kind: CGFloat] {
        var x = start, out: [Dictation.Kind: CGFloat] = [:]
        for k in order {
            let w = widths[k] ?? 0
            out[k] = x + w / 2
            x += w + spacing
        }
        return out
    }
}
