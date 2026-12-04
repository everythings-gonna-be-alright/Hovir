import AVFoundation
import SwiftUI

/// A recording (a voice memo, a dictation kept with its audio) as the player's voice: the player shows its text
/// and plays the recording itself, each line its share of the audio, by characters (the transcript has no word
/// times). Speed, skipping, the slider and the Lock Screen work as for reading aloud.
@MainActor
final class RecordingVoice: ReadingVoice {
    private let player: AVAudioPlayer?
    private var span: Range<TimeInterval>?

    init(url: URL) {
        player = try? AVAudioPlayer(contentsOf: url)
        player?.enableRate = true
        player?.prepareToPlay()
    }

    var duration: TimeInterval { player?.duration ?? 0 }

    /// An exact place to start from (the waveform dragged, skipped 15 s): the next say() of the line it's in
    /// starts there, not at the line's or sentence's start
    var startAt: TimeInterval?

    /// Where it is in the recording: the place it will start from, else the player's own
    var place: TimeInterval { startAt ?? player?.currentTime ?? 0 }

    var speed: Float = 1 { didSet { player?.rate = speed } }

    /// Where a line is in the recording: its share of the characters, from where the text being said starts
    /// in it (the slider can start a line from one of its sentences: `from` characters in).
    nonisolated static func span(line i: Int, of lines: [String], from: Int = 0, duration: TimeInterval) -> Range<TimeInterval> {
        let lengths = lines.map(\.count), total = Double(max(lengths.reduce(0, +), 1))
        guard lines.indices.contains(i) else { return duration..<duration }
        let before = Double(lengths[..<i].reduce(0, +))
        let start = (before + Double(min(max(from, 0), lengths[i]))) / total * duration
        let end = (before + Double(lengths[i])) / total * duration
        return start..<max(end, start)
    }

    private var line = 0
    private var lines: [String] = []

    func reading(line: Int, of lines: [String]) {
        self.line = line
        self.lines = lines
    }

    var lineProgress: Double? {
        guard let player, lines.indices.contains(line) else { return nil }
        let whole = Self.span(line: line, of: lines, duration: player.duration)
        guard whole.upperBound > whole.lowerBound else { return 0 }
        return min(max((player.currentTime - whole.lowerBound) / (whole.upperBound - whole.lowerBound), 0), 1)
    }

    func say(_ text: String, lang: String) async -> Bool {
        guard let player, lines.indices.contains(line) else { return false }
        let from = lines[line].count - text.count   // started from a sentence: the rest of the line
        var span = Self.span(line: line, of: lines, from: from, duration: player.duration)
        // an exact place asked for inside this line: from there
        if let at = startAt {
            startAt = nil
            let whole = Self.span(line: line, of: lines, duration: player.duration)
            if at >= whole.lowerBound && at < whole.upperBound { span = at..<whole.upperBound }
        }
        // carrying on from the line before: already there, no jump (a jump clicks)
        if !player.isPlaying || abs(player.currentTime - span.lowerBound) > 0.25 { player.currentTime = span.lowerBound }
        player.rate = speed
        guard player.isPlaying || player.play() else { return false }
        while player.isPlaying && player.currentTime < span.upperBound - 0.03 {
            try? await Task.sleep(for: .milliseconds(40))
            if Task.isCancelled { return true }
        }
        return true
    }

    /// Paused, not rewound: play() reads the line again from its start (say() moves there).
    func stop() { player?.pause() }
}

/// Moving through a recording by hand, like tape: dragged, it plays at the finger's speed (faster is higher,
/// backwards plays backwards); held ⏪ ⏩ wind it fast. Varispeed changes speed and pitch together, as tape
/// does; backwards plays a reversed copy of the recording (made once, in the temporary folder).
@MainActor
final class TapeDeck {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let varispeed = AVAudioUnitVarispeed()
    private let forward: AVAudioFile
    private var backward: AVAudioFile?
    let duration: TimeInterval
    private let rate: Double

    /// the run playing now: where it started and which way
    private var from: TimeInterval = 0
    private var direction: Double = 1
    private var running = false

    init?(url: URL) {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else { return nil }
        forward = file
        rate = file.processingFormat.sampleRate
        duration = Double(file.length) / rate
        engine.attach(node)
        engine.attach(varispeed)
        engine.connect(node, to: varispeed, format: file.processingFormat)
        engine.connect(varispeed, to: engine.mainMixerNode, format: file.processingFormat)
        backward = Self.reversed(file)
    }

    /// The recording backwards, as a file of its own (so a backwards run is one segment, like a forward one).
    private static func reversed(_ file: AVAudioFile) -> AVAudioFile? {
        let format = file.processingFormat
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil else { return nil }
        let n = Int(buffer.frameLength)
        for c in 0..<Int(format.channelCount) {
            guard let ch = buffer.floatChannelData?[c] else { return nil }
            var i = 0, j = n - 1
            while i < j { (ch[i], ch[j]) = (ch[j], ch[i]); i += 1; j -= 1 }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tape-\(UUID().uuidString).caf")
        do {
            let out = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32,
                                      interleaved: format.isInterleaved)
            try out.write(from: buffer)
        } catch { return nil }
        return try? AVAudioFile(forReading: url)
    }

    /// Where the tape is, in seconds.
    var position: TimeInterval {
        guard running, let now = node.lastRenderTime, let t = node.playerTime(forNodeTime: now) else { return from }
        return min(max(from + direction * Double(t.sampleTime) / t.sampleRate, 0), duration)
    }

    /// Plays from `at` the given way (1 ahead, -1 back) at `speed` (0.25...4, pitch with it). Carries on the
    /// run already going when it's the same way and near the place; else starts a new one there.
    func run(at: TimeInterval, direction: Double, speed: Float) {
        varispeed.rate = min(max(speed, 0.25), 4)
        if running && direction == self.direction && abs(position - at) < 0.3 {
            if !node.isPlaying { node.play() }
            return
        }
        let file = direction > 0 ? forward : (backward ?? forward)
        let start = direction > 0 ? at : duration - at
        let frame = AVAudioFramePosition(min(max(start, 0), duration) * rate)
        guard frame < file.length else { pause(); return }
        if !engine.isRunning { try? engine.start() }
        node.stop()
        node.scheduleSegment(file, startingFrame: frame, frameCount: AVAudioFrameCount(file.length - frame), at: nil)
        from = min(max(at, 0), duration)
        self.direction = direction > 0 ? 1 : -1
        running = true
        node.play()
    }

    /// Held still: silent where it is.
    func pause() {
        guard running else { return }
        from = position
        node.stop()
        running = false
    }

    /// Done: off.
    func stop() {
        pause()
        engine.pause()
    }

    deinit {
        if let url = backward?.url { try? FileManager.default.removeItem(at: url) }
    }
}

/// A recording's waveform in the player: a strip of its loudness moving under a fixed playhead in the middle
/// (as Voice Memos), what's been heard to its left in the text's colour. Drag it to move through the recording,
/// heard as you go (the TapeDeck).
struct RecordingWaveform: View {
    let url: URL
    /// 0...1: where it is
    let progress: Double
    let duration: TimeInterval
    /// the finger went down on it
    let began: () -> Void
    /// where the finger has taken it (0...1), and how fast (of the whole, a second; ahead positive)
    let moved: (Double, Double) -> Void
    /// the finger lifted
    let ended: () -> Void
    @State private var bars: [Float] = []
    /// where it was when the finger went down
    @State private var grabbed: Double?

    /// points a second of recording takes on the strip
    private static let barWidth: CGFloat = 3, barGap: CGFloat = 2
    private var stripWidth: CGFloat { CGFloat(bars.count) * (Self.barWidth + Self.barGap) }

    var body: some View {
        GeometryReader { g in
            let mid = g.size.width / 2
            let x = mid - CGFloat(progress) * stripWidth
            ZStack(alignment: .leading) {
                // the strip, drawn once, slid under the playhead: faint, and again in full colour where heard
                // (masked to the playhead's left, so no bar is recoloured as it moves)
                WaveStrip(bars: bars, barWidth: Self.barWidth, gap: Self.barGap)
                    .equatable()
                    .foregroundStyle(Color.primary.opacity(0.22))
                    .offset(x: x)
                ZStack(alignment: .leading) {
                    WaveStrip(bars: bars, barWidth: Self.barWidth, gap: Self.barGap)
                        .equatable()
                        .foregroundStyle(Color.primary)
                        .offset(x: x)
                }
                .frame(width: g.size.width, height: g.size.height, alignment: .leading)
                .mask(alignment: .leading) { Rectangle().frame(width: mid) }
                // the playhead, fixed in the middle
                Capsule()
                    .fill(Color.brand)
                    .frame(width: 2, height: g.size.height + 10)
                    .offset(x: mid - 1)
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .leading)
            .clipped()
            // the strip fades out at both ends
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                                         .init(color: .black, location: 0.88), .init(color: .clear, location: 1)],
                                 startPoint: .leading, endPoint: .trailing))
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    if grabbed == nil { grabbed = progress; began() }
                    guard stripWidth > 0, let start = grabbed else { return }
                    // dragged left: ahead (the strip moves under the playhead)
                    let at = min(max(start - Double(v.translation.width / stripWidth), 0), 1)
                    moved(at, -Double(v.velocity.width / stripWidth))
                }
                .onEnded { _ in
                    grabbed = nil
                    ended()
                })
        }
        .frame(height: 56)
        // ten bars a second (at most 600: a long recording gets fewer a second), so the strip stays light
        .task(id: url) { bars = await Self.levels(url, count: min(max(Int(duration * 10), 40), 600)) }
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { direction in
            began()
            moved(min(max(progress + (direction == .increment ? 0.1 : -0.1), 0), 1), 0)
            ended()
        }
    }

    /// The recording's loudness in `count` bars (0...1, the loudest 1), read off the main thread.
    nonisolated static func levels(_ url: URL, count: Int) async -> [Float] {
        await Task.detached(priority: .utility) {
            guard let file = try? AVAudioFile(forReading: url), file.length > 0,
                  let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
                  (try? file.read(into: buffer)) != nil, let samples = buffer.floatChannelData?[0] else { return [] }
            let n = Int(buffer.frameLength), per = max(n / count, 1)
            var out: [Float] = []
            for b in 0..<count {
                let start = b * per, end = min(start + per, n)
                guard start < end else { out.append(0); continue }
                var sum: Float = 0
                for k in start..<end { sum += samples[k] * samples[k] }
                out.append((sum / Float(end - start)).squareRoot())
            }
            let peak = max(out.max() ?? 0, 0.0001)
            return out.map { min(1, $0 / peak) }
        }.value
    }
}

/// The waveform's bars, drawn in one go (a Canvas, rendered by Metal) in the foreground style. Equatable: the
/// same bars aren't drawn again as the strip moves.
private struct WaveStrip: View, Equatable {
    let bars: [Float]
    let barWidth: CGFloat
    let gap: CGFloat

    var body: some View {
        Canvas { ctx, size in
            for (i, level) in bars.enumerated() {
                let h = max(3, CGFloat(level) * size.height)
                let rect = CGRect(x: CGFloat(i) * (barWidth + gap), y: (size.height - h) / 2, width: barWidth, height: h)
                ctx.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2), with: .foreground)
            }
        }
        .frame(width: CGFloat(bars.count) * (barWidth + gap))
        .drawingGroup()
    }
}
