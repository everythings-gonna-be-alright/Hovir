import Foundation

/// The keyboard's redo of a held (push-to-talk) message: which part of the message is replaced, from the text
/// around the cursor. Pure, so it's tested in the app's tests.
enum RedoRegion {
    /// How many characters at the start of `message` stay: 0 when the cursor is at its end or its start (all of
    /// it is redone), k when the cursor is inside it after k characters; nil when the message isn't by the cursor
    /// any more (typed past, moved away, the field changed). A selection counts as the cursor at its start.
    static func keep(message: String, before: String, after: String, selected: String? = nil) -> Int? {
        guard !message.isEmpty else { return nil }
        let after = (selected ?? "") + after
        if before.hasSuffix(message) { return 0 }
        let chars = Array(message)
        for k in 0..<chars.count {
            let head = String(chars[..<k]), tail = String(chars[k...])
            if before.hasSuffix(head) && after.hasPrefix(tail) { return k }
        }
        return nil
    }
}
