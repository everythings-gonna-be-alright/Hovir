import AudioToolbox
import SwiftUI
import UIKit

/// Transparent multi-touch surface over the full keyboard, in plain UIKit (SwiftUI's containers deliver only one
/// finger). A key fires as the finger lands, so fast two-thumb typing never loses a key.
///
/// Which key a touch means:
/// 1. Compensation: thumbs land below (and a little beside) what the eye aims at, more so on lower rows
///    (measured 2.5 pt on the top row to 8 pt on the bottom). Each row learns its own offset from this user's
///    letter taps, slowly; a letter deleted right after is not learned from. Saved between sessions.
/// 2. Near a key's edge, the keys around the touch compete: how close the touch is to each key's center
///    (a Gaussian over the key size) times how plausible that letter is after the word so far (`prior`, from
///    the system spell checker). A touch in the middle of a key is always that key.
final class KeyTouchSurface: UIView {
    /// key -> frame in window coordinates (SwiftUI's .global inside the keyboard)
    var frames: [AnyHashable: CGRect] = [:]
    /// suggestion-strip slots: hit only exactly (no compensation, no nearest-key)
    var stripFrames: [AnyHashable: CGRect] = [:]
    var down: (AnyHashable) -> Void = { _ in }
    var up: (AnyHashable) -> Void = { _ in }
    /// a finger on a key moved: how far from where it landed (space-bar trackpad, swipes on space and delete)
    var moved: (AnyHashable, CGSize) -> Void = { _, _ in }
    private var starts: [ObjectIdentifier: CGPoint] = [:]
    /// How plausible a key is right now (letters: does the word so far + it still lead to a word). 1 = no opinion.
    var prior: (AnyHashable) -> Double = { _ in 1 }
    /// true for keys that type a letter (only those learn compensation and compete on language)
    var isLetter: (AnyHashable) -> Bool = { _ in false }
    private var active: [ObjectIdentifier: AnyHashable] = [:]

    private var rowBias: [Int: CGPoint]
    private var touchesSinceSave = 0
    /// the last learning step, undone if the next key is delete
    private var lastLearned: (row: Int, before: CGPoint, at: Date)?
    private static let biasKey = "touchRowBias"
    private static let maxBias = CGPoint(x: 6, y: 12)
    private static let defaultBias = CGPoint(x: 0, y: 4)

    override init(frame: CGRect) {
        let saved = UserDefaults.standard.dictionary(forKey: Self.biasKey) as? [String: [Double]] ?? [:]
        rowBias = Dictionary(uniqueKeysWithValues: saved.compactMap { k, v in
            Int(k).flatMap { v.count == 2 ? ($0, CGPoint(x: v[0], y: v[1])) : nil }
        })
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        isExclusiveTouch = false
        // Not .clear: iOS decides which process gets a touch from what is drawn there, before any of our code
        // runs. Over fully transparent pixels (gaps, keys mid-redraw) a fast tap could go to the app behind
        // the keyboard and never arrive. A practically invisible fill makes every point of the keyboard ours.
        backgroundColor = UIColor(white: 0.5, alpha: 0.002)
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: rows

    /// Row index (0 = top) of a y position: rows are the distinct key tops.
    private func row(at y: CGFloat) -> Int {
        let tops = Array(Set(frames.values.map { ($0.minY).rounded() })).sorted()
        guard !tops.isEmpty else { return 0 }
        var best = 0
        for (i, top) in tops.enumerated() where y >= top - 6 { best = i }
        return best
    }

    private func rowOf(_ f: CGRect) -> Int { row(at: f.midY) }

    private func bias(_ row: Int) -> CGPoint { rowBias[row] ?? Self.defaultBias }

    // MARK: choosing a key

    private func key(at raw: CGPoint) -> AnyHashable? {
        if let hit = stripFrames.first(where: { $0.value.contains(raw) }) { return hit.key }
        guard !frames.isEmpty else { return nil }
        // the band above the top row is only room for callouts: taps there (beyond a small margin) are ignored
        if let top = frames.values.map(\.minY).min(), raw.y < top - 12 { return nil }
        let b = bias(row(at: raw.y))
        let p = CGPoint(x: raw.x - b.x, y: raw.y - b.y)  // where the user aimed

        // the key under the point (or nearest), as before
        let direct = frames.first(where: { $0.value.contains(p) })?.key
            ?? frames.min { distance(p, $0.value) < distance(p, $1.value) }?.key
        guard let direct, let df = frames[direct], isLetter(direct) else { return direct }

        // in the middle 50% of a letter key: no contest
        let nx = abs(p.x - df.midX) / (df.width / 2), ny = abs(p.y - df.midY) / (df.height / 2)
        if nx < 0.5 && ny < 0.5 { return direct }

        // near an edge: letters around the touch compete, closeness x plausibility
        var best = direct, bestScore = -1.0
        for (k, f) in frames where isLetter(k) {
            let dx = (p.x - f.midX) / (f.width * 0.5), dy = (p.y - f.midY) / (f.height * 0.55)
            let d2 = Double(dx * dx + dy * dy)
            guard d2 < 4 else { continue }  // only keys around the touch
            let score = exp(-d2) * prior(k)
            if score > bestScore { bestScore = score; best = k }
        }
        return best
    }

    private func distance(_ p: CGPoint, _ r: CGRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX), dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return dx * dx + dy * dy
    }

    // MARK: learning

    /// Moves the row's bias a little toward this touch's offset from the chosen letter's center. Slow, so a
    /// stray tap barely counts.
    private func learn(_ raw: CGPoint, _ k: AnyHashable) {
        guard isLetter(k), let f = frames[k] else { return }
        let r = rowOf(f)
        let before = bias(r)
        let dx = raw.x - f.midX, dy = raw.y - f.midY
        // ignore wild taps (more than a key away)
        guard abs(dx) < f.width, abs(dy) < f.height else { return }
        rowBias[r] = CGPoint(x: min(Self.maxBias.x, max(-Self.maxBias.x, before.x * 0.95 + dx * 0.05)),
                             y: min(Self.maxBias.y, max(-Self.maxBias.y, before.y * 0.95 + dy * 0.05)))
        lastLearned = (r, before, Date())
        touchesSinceSave += 1
        if touchesSinceSave >= 20 { save() }
    }

    /// Delete right after a letter: it was probably the wrong key, so forget what it taught.
    private func unlearnIfCorrection() {
        guard let l = lastLearned, Date().timeIntervalSince(l.at) < 2 else { return }
        rowBias[l.row] = l.before
        lastLearned = nil
    }

    private func save() {
        touchesSinceSave = 0
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: rowBias.map { (String($0.key), [Double($0.value.x), Double($0.value.y)]) }),
                                  forKey: Self.biasKey)
    }

    #if DEBUG
    private var hitchLink: CADisplayLink?
    private var lastFrame: CFTimeInterval = 0
    /// DEBUG: logs main-thread stalls (frames more than ~2 refreshes apart)
    @objc private func frameTick(_ link: CADisplayLink) {
        if lastFrame > 0 {
            let gap = (link.timestamp - lastFrame) * 1000
            if gap > 34 { Self.debug("HITCH \(Int(gap)) ms") }
        }
        lastFrame = link.timestamp
    }
    #endif

    // MARK: the views around the keyboard

    /// iOS wraps the keyboard in container views and a hosted window with multi-touch off and system gesture
    /// recognizers that hold a touch's began until they give up: a second finger then never arrives, or arrives
    /// only after the first lifts. iOS re-creates/re-attaches those views (new app, keyboard shown again), so
    /// this runs whenever the surface joins a window and before every touch. Returns what it had to change.
    @discardableResult
    func unlockContainers() -> Int {
        var changed = 0
        var v: UIView? = self
        while let x = v {
            if !x.isMultipleTouchEnabled { x.isMultipleTouchEnabled = true; changed += 1 }
            if x.isExclusiveTouch { x.isExclusiveTouch = false; changed += 1 }
            for g in x.gestureRecognizers ?? [] where g.delaysTouchesBegan || g.delaysTouchesEnded {
                g.delaysTouchesBegan = false
                g.delaysTouchesEnded = false
                changed += 1
            }
            v = x.superview
        }
        return changed
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        #if DEBUG
        // a display link holds its target: left running, it kept this surface (and the keyboard) alive for good
        if window == nil { hitchLink?.invalidate(); hitchLink = nil }
        #endif
        guard let window else { return }
        Self.debug("joined window, unlocked \(unlockContainers())")
        #if DEBUG
        if hitchLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(frameTick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)  // ProMotion idles low
            link.add(to: .main, forMode: .common)
            hitchLink = link
        }
        #endif
        #if DEBUG
        if !(window.gestureRecognizers ?? []).contains(where: { $0 is TouchSpy }) { window.addGestureRecognizer(TouchSpy()) }
        #endif
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        unlockContainers()
    }

    // MARK: touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let fixed = unlockContainers()
        if fixed > 0 { Self.debug("iOS had reset \(fixed) container settings; unlocked again") }
        Self.debug("began \(touches.count) (event \(event?.allTouches?.count ?? -1)) active \(active.count)")
        for t in touches {
            let raw = t.location(in: nil)
            guard let k = key(at: raw) else { Self.debug("  no key at \(Int(raw.x)),\(Int(raw.y))"); continue }
            let b = bias(row(at: raw.y))
            Self.debug("  \(k.base) at \(Int(raw.x)),\(Int(raw.y)) bias \(Int(b.x)),\(Int(b.y))")
            if isLetter(k) { learn(raw, k) } else if "\(k.base)" == "delete" { unlearnIfCorrection() }
            active[ObjectIdentifier(t)] = k
            starts[ObjectIdentifier(t)] = raw
            let t0 = CACurrentMediaTime()
            down(k)
            let ms = (CACurrentMediaTime() - t0) * 1000
            if ms > 8 { Self.debug("  SLOW handler \(Int(ms)) ms") }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        // a second finger iOS doesn't deliver can show up as the event holding more touches than we track
        if let all = event?.allTouches, all.count > active.count { Self.debug("moved: event has \(all.count), tracking \(active.count)") }
        for t in touches {
            let id = ObjectIdentifier(t)
            guard let k = active[id], let s = starts[id] else { continue }
            let p = t.location(in: nil)
            moved(k, CGSize(width: p.x - s.x, height: p.y - s.y))
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        Self.debug("ended \(touches.count)")
        finish(touches)
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        Self.debug("CANCELLED \(touches.count)")
        finish(touches)
    }

    private func finish(_ touches: Set<UITouch>) {
        for t in touches {
            starts.removeValue(forKey: ObjectIdentifier(t))
            if let k = active.removeValue(forKey: ObjectIdentifier(t)) { up(k) }
        }
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        if newWindow == nil {
            save()
            #if DEBUG
            hitchLink?.invalidate()  // a display link keeps its target alive
            hitchLink = nil
            #endif
        }
        super.willMove(toWindow: newWindow)
    }

    /// Drops the callbacks (they capture the keyboard view and its model: a cycle through this surface).
    func disconnect() {
        down = { _ in }
        up = { _ in }
        moved = { _, _ in }  // it holds the keyboard view too: kept, every keyboard shown stayed in memory
        prior = { _ in 1 }
        isLetter = { _ in false }
        active.removeAll()
    }

    /// DEBUG: touch log in the App Group (keyboard-touch.log), read from the Mac through the app
    #if DEBUG
    private static let logQueue = DispatchQueue(label: "hovir.kb.log", qos: .utility)
    #endif

    /// Written on a background queue: logging must not slow the keys it measures.
    static func debug(_ s: String) {
        #if DEBUG
        let line = Data("\(Date().timeIntervalSince1970) \(s)\n".utf8)
        logQueue.async {
            guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Bridge.appGroup) else { return }
            let url = dir.appendingPathComponent("keyboard-touch.log")
            if let h = try? FileHandle(forWritingTo: url) {
                // capped: past 1 MB the older half goes
                if h.seekToEndOfFile() > 1_000_000, let all = try? Data(contentsOf: url) {
                    try? h.close()
                    try? (all.suffix(500_000) + line).write(to: url)
                } else {
                    h.write(line); try? h.close()
                }
            }
            else { try? line.write(to: url) }
        }
        #endif
    }
}

#if DEBUG
/// DEBUG: sees every touch the keyboard's window receives (before any view), never interferes. If it logs a
/// touch the surface didn't get, the loss is inside the process; if neither sees it, iOS never delivered it.
final class TouchSpy: UIGestureRecognizer {
    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }
    convenience init() { self.init(target: nil, action: nil) }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for t in touches {
            let p = t.location(in: nil)
            KeyTouchSurface.debug("SPY began at \(Int(p.x)),\(Int(p.y)) view \(t.view.map { "\(type(of: $0))" } ?? "nil") all \(event.allTouches?.count ?? 0)")
        }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if event.allTouches?.allSatisfy({ $0.phase == .ended || $0.phase == .cancelled }) ?? true { state = .failed }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
#endif
