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

    private let queue = ListeningQueue.shared
    private var follow: AnyCancellable?
    private var watch: AnyCancellable?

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
                if m.session?.state == .finished, let item = self.item {
                    self.queue.finished(item)
                    switch self.queue.repeatMode {
                    case .one:
                        m.session?.play()   // the same item again, from its start
                    case .all where self.queue.nextUnfinished == nil:
                        // everything heard: the queue from its first item again (one item alone: it again)
                        if self.queue.items.first?.id == item.id { self.queue.loop(); m.session?.play() } else { self.queue.loop() }
                    default:
                        if self.queue.nextUnfinished != nil { self.queue.playOn() }
                    }
                }
            }
        }
        Task { await m.load() }
    }
}

/// The mini player: what's reading, play/pause and skip; a tap opens the full player.
struct MiniPlayer: View {
    @ObservedObject var nowPlaying: NowPlaying

    var body: some View {
        if let model = nowPlaying.model {
            if let session = model.session {
                MiniPlayerRow(nowPlaying: nowPlaying, model: model, session: session)
            } else {
                // still opening the page: the tile and the title
                HStack(spacing: 12) {
                    ListenTile(initial: ListenFacts.initial(model), size: 32)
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
                ListenTile(initial: ListenFacts.initial(model), size: 32)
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
        let shown = nowPlaying.model != nil && !nowPlaying.expanded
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

/// What the player and the mini player show about the reading: how long it takes (estimated from the words and the
/// speed; a recording, its own length), and the tile standing for it (the site's initial; a waveform for a
/// recording or plain text).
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

    /// the site's first letter; nil for a recording or text with no page (a waveform there)
    @MainActor static func initial(_ model: ListenModel) -> String? {
        guard model.recording == nil, let site = model.url.flatMap(HistoryView.site), let c = site.first else { return nil }
        return String(c).uppercased()
    }
}

/// The square standing for what's playing: the site's initial on Hovir's blue-to-violet, or a waveform.
struct ListenTile: View {
    let initial: String?
    /// shown when there's no initial
    var symbol = "waveform"
    var size: CGFloat = 56

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
            .fill(LinearGradient(colors: [Color.brand, Color(red: 0.49, green: 0.23, blue: 0.93)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
            .overlay {
                if let initial {
                    Text(initial).font(.system(size: size * 0.45, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                } else {
                    Image(systemName: symbol).font(.system(size: size * 0.4, weight: .bold)).foregroundStyle(.white)
                }
            }
            .accessibilityHidden(true)
    }
}
