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
                    if self.queue.nextUnfinished != nil { self.queue.playOn() }
                }
            }
        }
        Task { await m.load() }
    }
}

/// The mini player: what's reading, play/pause and skip; a tap opens the full player.
struct MiniPlayer: View {
    @ObservedObject var nowPlaying: NowPlaying
    @ObservedObject private var queue = ListeningQueue.shared

    var body: some View {
        if let model = nowPlaying.model {
            HStack(spacing: 12) {
                Image(systemName: "waveform")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Color.brand.gradient, in: .rect(cornerRadius: 8, style: .continuous))
                    .symbolEffect(.variableColor.iterative, isActive: model.session?.state == .playing)
                Text(nowPlaying.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    guard let session = model.session else { return }
                    session.state == .playing ? session.pause() : session.play()
                } label: {
                    Image(systemName: model.session?.state == .playing ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 36, height: 36)
                }
                .disabled(model.session == nil)
                .accessibilityLabel(model.session?.state == .playing ? "Pause" : "Play")
                if !queue.upNext.isEmpty {
                    Button { nowPlaying.playNext() } label: {
                        Image(systemName: "forward.fill").font(.body).frame(width: 32, height: 36)
                    }
                    .accessibilityLabel("Play Next")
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
