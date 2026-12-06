import Combine
import SwiftUI

/// What Listen is reading right now, independent of the player sheet: swiping the player down leaves it
/// playing, and a mini player sits above the tab bar (iOS's Liquid Glass tab bar accessory) until it's opened
/// again or stopped. Follows ListeningQueue: when the queue's current item changes, the reading switches; when
/// an article ends, Up Next goes on, with the sheet open or not and with the screen locked.
@MainActor
final class NowPlaying: ObservableObject {
    static let shared = NowPlaying()

    /// reading (nil: nothing; the mini player and the sheet are gone)
    @Published private(set) var model: ListenModel?
    @Published private(set) var item: ListeningQueue.Item?
    /// the full player is open (false: minimised to the mini player)
    @Published var expanded = false
    /// a screen's own bottom bar needs the mini player's place (History's Select mode: Copy, Share, Delete)
    @Published var makingRoom = false

    private let queue = ListeningQueue.shared
    private var follow: AnyCancellable?
    private var watch: AnyCancellable?
    /// the item's end was handled (the model reports "finished" several times before the next item takes over:
    /// handled more than once, the queue moved on twice and skipped an item)
    private var endHandled = false

    private init() {
        follow = queue.$current.sink { [weak self] item in
            // $current fires before the change: switch on the next turn, when the queue is consistent
            DispatchQueue.main.async { self?.switchTo(item) }
        }
    }

    /// Reads this now, in the full player (History's Listen).
    func open(_ source: ListeningQueue.Source) {
        expanded = true
        queue.play(source)
    }

    /// Done: stops reading; Up Next waits.
    func stop() {
        expanded = false
        queue.stop()
    }

    /// The next item of Up Next (the player's Play Next, the mini player's skip).
    func playNext() { queue.advance() }
    func playPrevious() { queue.back() }

    /// The title the mini player and Lock Screen show: the article's headline once it's loaded.
    var title: String {
        if let session = model?.session {
            return session.article.title.isEmpty ? (session.lines.first ?? item?.title ?? "") : session.article.title
        }
        return item?.title ?? ""
    }

    private func switchTo(_ next: ListeningQueue.Item?) {
        guard next?.id != item?.id else { return }
        #if DEBUG
        NSLog("Hovir queue: now %@", next?.title ?? "nothing")
        #endif
        let previous = model
        item = next
        guard let next else {
            previous?.close()
            model = nil
            watch = nil
            expanded = false
            return
        }
        // another item follows: keep the background audio up (the screen may be locked) and the speed
        previous?.close(keepPlayback: true)
        endHandled = false
        let m = ListenModel.make(for: next)
        model = m
        // the first item opens the full player; the next ones follow in whatever view the user left
        if previous == nil { expanded = true }
        watch = m.objectWillChange.sink { [weak self, weak m] in
            DispatchQueue.main.async {
                guard let self, let m, m === self.model else { return }
                self.objectWillChange.send()
                // the article ended: noted (it isn't left halfway), and on to the next one not yet heard to the end
                // (after it, else one left halfway earlier in the list)
                guard m.session?.state == .finished, let item = self.item else { self.endHandled = false; return }
                guard !self.endHandled else { return }
                self.endHandled = true
                self.queue.finished(item)
                switch self.queue.repeatMode {
                case .one:
                    m.session?.play()   // the same item again, from its start
                case .all:
                    // the queue in its order, round and round (one item alone: it again)
                    if self.queue.next != nil { self.queue.advance() } else { m.session?.play() }
                case .off:
                    if self.queue.nextUnfinished != nil { self.queue.playOn() }
                }
            }
        }
        Task { await m.load() }
    }
}

/// The mini player: what's reading, play/pause and skip; a tap opens the full player. Swiped to the left, it stops:
/// the content follows the finger (shrinking and fading a little) and a stop sign grows in from the right; past
/// the point of no return the sign turns solid red with a tick of haptic; let go there (or flick) and the content
/// flies off, the reading stops and iOS takes the island away. (The island itself is iOS's tab bar accessory: an
/// app can move only what's in it.)
struct MiniPlayer: View {
    @ObservedObject var nowPlaying: NowPlaying
    @State private var drag: CGFloat = 0
    @State private var width: CGFloat = 320
    /// how far is far enough to stop
    private let threshold: CGFloat = 90

    private var progress: Double { min(1, Double(-drag / threshold)) }
    private var armed: Bool { -drag >= threshold }

    var body: some View {
        ZStack(alignment: .trailing) {
            // the stop sign, revealed as the content moves away from it
            Image(systemName: "stop.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(armed ? .white : Color.primary)
                .frame(width: 34, height: 34)
                .background(armed ? AnyShapeStyle(Color.red.gradient) : AnyShapeStyle(Color.primary.opacity(0.12)),
                            in: .circle)
                .scaleEffect(0.5 + 0.5 * progress * (armed ? 1.1 : 1))
                .opacity(progress)
                .padding(.trailing, 10)
                .animation(.spring(response: 0.25, dampingFraction: 0.6), value: armed)
                .accessibilityHidden(true)
            content
                .offset(x: drag)
                .scaleEffect(1 - 0.06 * progress, anchor: .leading)
                .opacity(1 - 0.6 * progress)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .gesture(DragGesture(minimumDistance: 14)
            .onChanged { v in
                // left only, and only when the swipe is sideways; past the stop point it drags heavier
                guard abs(v.translation.width) > abs(v.translation.height) || drag != 0 else { return }
                let x = min(0, v.translation.width)
                drag = x < -threshold ? -threshold + (x + threshold) * 0.5 : x
            }
            .onEnded { v in
                if armed || v.predictedEndTranslation.width < -240 {
                    withAnimation(.easeIn(duration: 0.18)) { drag = -width }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                        nowPlaying.stop()
                        drag = 0
                    }
                } else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { drag = 0 }
                }
            })
        .sensoryFeedback(.impact(weight: .medium), trigger: armed) { _, now in now }
        .accessibilityAction(named: "Stop") { nowPlaying.stop() }
    }

    @ViewBuilder private var content: some View {
        if let model = nowPlaying.model {
            if let session = model.session {
                MiniPlayerRow(nowPlaying: nowPlaying, model: model, session: session)
            } else {
                // still opening the page: the tile and the title
                HStack(spacing: 12) {
                    ListenTile(kind: ListenFacts.kind(model), size: 32)
                    Text(nowPlaying.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ProgressView().controlSize(.small).padding(.trailing, 10)
                }
                .padding(.leading, 10)
            }
        }
    }
}

/// The mini player, ring and skip: the tile, the title with the site and the time left, pause inside a ring that
/// fills as the reading goes on, and the next item of the queue (as the player's ⏩). A tap elsewhere opens the player.
private struct MiniPlayerRow: View {
    @ObservedObject var nowPlaying: NowPlaying
    @ObservedObject private var queue = ListeningQueue.shared
    @ObservedObject var model: ListenModel
    @ObservedObject var session: ReadingSession

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let progress = min(max(session.position(at: context.date), 0), 1)
            let left = ListenFacts.duration(model, session) * (1 - progress)
            HStack(spacing: 12) {
                ListenTile(kind: ListenFacts.kind(model), size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(nowPlaying.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text([model.url.flatMap(HistoryView.site), String(format: "%@ left".localized, ListenFacts.clock(left))]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    session.state == .playing ? session.pause() : session.play()
                } label: {
                    ZStack {
                        Circle().stroke(Color.primary.opacity(0.18), lineWidth: 2.5)
                        Circle().trim(from: 0, to: progress)
                            .stroke(Color.primary, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Image(systemName: session.state == .playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .frame(width: 34, height: 34)
                    .contentShape(Circle())
                }
                .accessibilityLabel(session.state == .playing ? "Pause" : "Play")
                .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
                Button { nowPlaying.playNext() } label: {
                    Image(systemName: "forward.fill").font(.body).frame(width: 32, height: 36)
                }
                .disabled(queue.next == nil)
                .opacity(queue.next == nil ? 0.35 : 1)
                .accessibilityLabel("Next")
            }
        }
        .buttonStyle(.plain)
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .contentShape(.rect)
        .onTapGesture { nowPlaying.expanded = true }
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens the player")
    }
}

extension View {
    /// The mini player above the tab bar while something reads with the player closed: iOS's own Liquid Glass
    /// tab bar accessory (iOS 26.1+), else a glass capsule floating over the bar.
    @ViewBuilder func miniPlayer(_ nowPlaying: NowPlaying) -> some View {
        let shown = nowPlaying.model != nil && !nowPlaying.expanded && !nowPlaying.makingRoom
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: shown) { MiniPlayer(nowPlaying: nowPlaying) }
        } else {
            overlay(alignment: .bottom) {
                if shown {
                    MiniPlayer(nowPlaying: nowPlaying)
                        .frame(height: 52)
                        .glass(in: .capsule)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 64)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
    }
}

/// What the player and the mini player show about the reading: how long it takes (estimated from its length and the
/// speed; a recording, its own length), and its History kind (the icon standing for it).
enum ListenFacts {
    /// from the characters at the reading's own pace (ReadingSession.charactersPerSecond, as the slider moves), so
    /// the times and the slider agree
    @MainActor static func duration(_ model: ListenModel, _ session: ReadingSession) -> TimeInterval {
        if model.recording != nil, model.recordingDuration > 0 { return model.recordingDuration }
        let characters = session.lines.reduce(0) { $0 + $1.count }
        return Double(characters) / (ReadingSession.charactersPerSecond * Double(max(session.speed, 0.5)))
    }

    /// m:ss
    static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// what's playing as a History kind (its icon and colour): the queue item's, else an article (a recording: a voice note)
    @MainActor static func kind(_ model: ListenModel) -> Dictation.Kind {
        NowPlaying.shared.item?.historyKind ?? (model.recording != nil ? .voiceNote : .article)
    }
}

/// What's playing, as History shows it: the kind's symbol in the kind's colour, no disc (a page or text: an article;
/// a voice memo: a voice note; a keyboard recording: the keyboard).
struct ListenTile: View {
    let kind: Dictation.Kind
    var size: CGFloat = 56

    var body: some View {
        Image(systemName: HistoryView.icon(kind))
            .font(.system(size: size * 0.55, weight: .medium))
            .foregroundStyle(HistoryView.color(kind))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
