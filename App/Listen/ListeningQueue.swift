import Foundation
import SwiftUI

/// The listening queue: a list of pages and texts to read, like a podcast queue. Shared pages and text join it
/// (played at once when nothing is playing, queued otherwise); History entries can be added too. When an item
/// ends the player takes the next. Items stay listed after they're played, until removed by hand. The list is
/// kept across launches (Application Support); what was playing doesn't start again by itself.
@MainActor
final class ListeningQueue: ObservableObject {
    static let shared = ListeningQueue(file: FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("up-next.json"))

    enum Source: Codable, Hashable {
        /// a web page
        case page(URL)
        /// text shared from another app
        case text(String)
        /// a History entry, read from its saved text
        case saved(Dictation)
    }

    struct Item: Codable, Identifiable, Hashable {
        var id = UUID()
        var source: Source

        /// What Up Next shows: a page's site (until it's opened), the first line of text, a saved entry's headline.
        var title: String {
            switch source {
            case .page(let url): HistoryView.site(url) ?? url.absoluteString
            case .text(let text): Self.firstLine(text)
            case .saved(let item): Self.firstLine(item.text)
            }
        }

        var symbol: String {
            switch source {
            case .page: "doc.text.fill"
            case .text: "text.quote"
            case .saved(let d): d.recording != nil ? "waveform" : "clock.arrow.circlepath"
            }
        }

        /// What it is, under its title in the queue: the site, shared text, a voice memo and its length, from History.
        var kind: String {
            switch source {
            case .page(let url): HistoryView.site(url) ?? "Web Page".localized
            case .text: "Shared Text".localized
            case .saved(let d) where d.recording != nil:
                "Voice Memo".localized + (d.duration > 0 ? " · " + ListenFacts.clock(d.duration) : "")
            case .saved: "From History".localized
            }
        }

        /// the site's initial for a page (nil: the symbol)
        var initial: String? {
            guard case .page(let url) = source, let c = HistoryView.site(url)?.first else { return nil }
            return String(c).uppercased()
        }

        private static func firstLine(_ text: String) -> String {
            let line = text.split(whereSeparator: \.isNewline).first.map(String.init)?
                .trimmingCharacters(in: .whitespaces) ?? ""
            return line.count > 80 ? String(line.prefix(80)) + "…" : line
        }
    }

    enum Added { case playing, queued, alreadyQueued }

    /// The list, in order: played items stay until they're removed by hand.
    @Published private(set) var items: [Item] = [] { didSet { save() } }
    /// being read (the player is open, or minimised, while this is set)
    @Published private(set) var current: Item? { didSet { if let current { lastPlayed = current.id }; save() } }
    /// the last item read: resume goes on after it
    private var lastPlayed: UUID?
    /// items read to the end (the others were left halfway: something played from History goes before them)
    private var done: Set<UUID> = []
    /// the last item queued (not played at once): the player says "Added to Up Next"
    @Published private(set) var lastQueued: Item?
    /// Listen's reading speed, kept from one item to the next
    var speed: Float = 1

    /// Off; the whole queue over again after its last item; or the item playing, over and over.
    enum Repeat: String, Codable { case off, all, one }
    @Published var repeatMode: Repeat = .off { didSet { save() } }

    private let file: URL

    private struct Saved: Codable {
        var items: [Item]
        var last: UUID?
        var done: [UUID]? = nil
        var repeatMode: Repeat? = nil
    }

    init(file: URL) {
        self.file = file
        guard let data = try? Data(contentsOf: file) else { return }
        if let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            items = saved.items
            lastPlayed = saved.last
            done = Set(saved.done ?? [])
            repeatMode = saved.repeatMode ?? .off
        } else if let old = try? JSONDecoder().decode([Item].self, from: data) {
            items = old   // the first version kept only what was still to come
        }
    }

    /// What follows: the items after the one playing (or, stopped, after the last one read).
    var upNext: [Item] {
        guard let anchor = current?.id ?? lastPlayed, let i = items.firstIndex(where: { $0.id == anchor }) else {
            return current == nil ? items : []
        }
        return Array(items[(i + 1)...])
    }

    /// What came before: the items before the one playing (stopped: up to and with the last one read).
    var earlier: [Item] {
        guard let anchor = current?.id ?? lastPlayed, let i = items.firstIndex(where: { $0.id == anchor }) else { return [] }
        return Array(items[..<(current == nil ? i + 1 : i)])
    }

    /// Heard to the end (else left halfway, or not played yet).
    func heard(_ item: Item) -> Bool { done.contains(item.id) }

    private func listed(_ source: Source) -> Bool {
        current?.source == source || items.contains { $0.source == source }
    }

    /// Shared or added: played now when nothing is playing, otherwise at the end of the list.
    @discardableResult
    func add(_ source: Source) -> Added {
        if listed(source) {
            // already listed (played before, or waiting): with nothing playing, shared again means "play it"
            guard current == nil, let item = items.first(where: { $0.source == source }) else { return .alreadyQueued }
            current = item
            return .playing
        }
        let item = Item(source: source)
        items.append(item)
        guard current != nil else {
            current = item
            return .playing
        }
        lastQueued = item
        return .queued
    }

    /// Added to the end of the list, whether or not something is playing (History's Up Next).
    @discardableResult
    func enqueue(_ source: Source) -> Added {
        if listed(source) { return .alreadyQueued }
        let item = Item(source: source)
        items.append(item)
        lastQueued = item
        return .queued
    }

    /// Plays this item of the list now.
    func play(_ item: Item) { current = item }

    /// Plays this now (History's Listen): an item already listed is played where it is; a new one goes right
    /// after what was playing, the rest of the list unchanged. With nothing playing, the last item read is
    /// where it goes: after it if it was read to the end, before it if it was left halfway (so it carries on
    /// after this one).
    func play(_ source: Source) {
        if let listed = items.first(where: { $0.source == source }) { return play(listed) }
        let item = Item(source: source)
        if let playing = current, let i = items.firstIndex(where: { $0.id == playing.id }) {
            items.insert(item, at: i + 1)
        } else if let last = lastPlayed, let i = items.firstIndex(where: { $0.id == last }) {
            items.insert(item, at: done.contains(last) ? i + 1 : i)
        } else {
            items.append(item)
        }
        current = item
    }

    /// ⏩: the item after the one playing; after the last, the first again when the queue repeats (else nil).
    var next: Item? {
        if let n = upNext.first { return n }
        guard repeatMode == .all, let first = items.first, first.id != current?.id else { return nil }
        return first
    }

    /// ⏩, or what's playing is done: the next item (nil at the end of a queue that doesn't repeat).
    func advance() { current = next }

    /// Repeating the queue and everything heard: from the first item again, all of it unheard.
    func loop() {
        done = []
        save()
        current = items.first
    }

    /// The item before the one playing (nil for the first, or with nothing playing).
    var previous: Item? {
        guard let id = current?.id, let i = items.firstIndex(where: { $0.id == id }), i > 0 else { return nil }
        return items[i - 1]
    }

    /// ⏪ at a track's start: the item before (the first stays where it is).
    func back() { if let previous { current = previous } }

    /// What plays when the current item ends: the first item after it not yet read to the end, else any such
    /// item earlier in the list (left halfway, it's still waiting); nil when everything has been heard.
    var nextUnfinished: Item? {
        upNext.first { !done.contains($0.id) }
            ?? items.first { $0.id != current?.id && !done.contains($0.id) }
    }

    /// The current item ended: on to the next unfinished one (nothing left: stops).
    func playOn() { current = nextUnfinished }

    /// This item was read to the end.
    func finished(_ item: Item) {
        guard done.insert(item.id).inserted else { return }   // noted once (the player reports it more often)
        save()
    }

    /// Done: nothing plays; resume() goes on after it.
    func stop() { current = nil }

    /// Goes on after the last item read.
    func resume() {
        guard current == nil, let next = upNext.first else { return }
        current = next
    }

    func move(from offsets: IndexSet, to destination: Int) { items.move(fromOffsets: offsets, toOffset: destination) }
    /// The list in this order (ids of the items shown, the playing one left where it is).
    func reorder(_ order: [UUID]) {
        var rest = order.compactMap { id in items.first { $0.id == id } }
        items = items.map { item in
            order.contains(item.id) && !rest.isEmpty ? rest.removeFirst() : item
        }
    }
    /// Swiped away. What's playing goes on playing.
    func remove(at offsets: IndexSet) { items.remove(atOffsets: offsets) }
    /// Remove All. What's playing goes on playing, as the last thing.
    func removeAll() { items = [] }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let ids = Set(items.map(\.id))
        try? JSONEncoder().encode(Saved(items: items, last: current?.id ?? lastPlayed, done: Array(done.intersection(ids)), repeatMode: repeatMode))
            .write(to: file, options: .atomic)
    }
}

/// The queue, from the player, in its order: what was played (dimmed; ✓ heard to the end), what's playing now (its
/// time left and a ring filling as it goes), and what's up next (numbered, the first marked Next), then what happens
/// at the end (stops, starts over, or repeats this one). Tap to play, hold and drag to reorder, swipe left to remove;
/// Clear empties the list. Nothing leaves it by itself. Opens scrolled to what's playing.
struct UpNextView: View {
    /// play this item now (the player switches to it)
    var play: (ListeningQueue.Item) -> Void
    @ObservedObject private var queue = ListeningQueue.shared
    @ObservedObject private var nowPlaying = NowPlaying.shared
    @Environment(\.dismiss) private var dismiss
    @State private var confirmRemoveAll = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    let earlier = queue.earlier, upNext = queue.upNext
                    if !earlier.isEmpty {
                        Section("Played") {
                            ForEach(earlier) { item in
                                Button { play(item) } label: { UpNextRow(item: item, state: .played(heard: queue.heard(item))) }
                                    .tint(.primary)
                            }
                            .onMove { move(earlier, $0, $1) }
                            .onDelete { remove(earlier, $0) }
                        }
                    }
                    if let current = queue.current {
                        Section {
                            UpNextRow(item: current, state: .playing).id(current.id)
                        } header: {
                            Text("Now Playing")
                        } footer: {
                            if queue.repeatMode == .one { Label("Repeating this one.", systemImage: "repeat.1") }
                        }
                    }
                    Section {
                        ForEach(Array(upNext.enumerated()), id: \.element.id) { n, item in
                            Button { play(item) } label: { UpNextRow(item: item, state: .upNext(n + 1)) }
                                .tint(.primary)
                        }
                        .onMove { move(upNext, $0, $1) }
                        .onDelete { remove(upNext, $0) }
                    } header: {
                        Text("Up Next")
                    } footer: {
                        if queue.items.isEmpty {
                            Text("Share a web page or text to Hovir while it reads, or add an article from History, and it waits here.")
                        } else {
                            // what happens after the last item, then how to arrange the list
                            VStack(alignment: .leading, spacing: 6) {
                                switch queue.repeatMode {
                                case .all: Label("Then the queue starts again from the top.", systemImage: "repeat")
                                case .one: EmptyView()
                                case .off: Label("Then playback stops.", systemImage: "stop.circle")
                                }
                                Text("Hold and drag to reorder, swipe left to remove.")
                            }
                        }
                    }
                }
                .onAppear { if let id = queue.current?.id { proxy.scrollTo(id, anchor: .center) } }
            }
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !queue.items.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Clear", role: .destructive) { confirmRemoveAll = true }
                            .tint(.red)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
            .confirmationDialog("Remove everything from the queue?", isPresented: $confirmRemoveAll, titleVisibility: .visible) {
                Button("Clear", role: .destructive) { withAnimation { queue.removeAll() } }
            } message: {
                Text("What's playing now finishes as usual.")
            }
        }
    }

    /// A section reordered: those items take their new order, in the places they had in the whole list.
    private func move(_ shown: [ListeningQueue.Item], _ offsets: IndexSet, _ destination: Int) {
        var order = shown
        order.move(fromOffsets: offsets, toOffset: destination)
        queue.reorder(order.map(\.id))
    }

    private func remove(_ shown: [ListeningQueue.Item], _ offsets: IndexSet) {
        let ids = Set(offsets.map { shown[$0].id })
        queue.remove(at: IndexSet(queue.items.indices.filter { ids.contains(queue.items[$0].id) }))
    }
}

/// A queue row: its place (played, playing, or its number up next), its tile, title and what it is.
private struct UpNextRow: View {
    enum State: Equatable { case played(heard: Bool), playing, upNext(Int) }
    let item: ListeningQueue.Item
    let state: State
    @ObservedObject private var nowPlaying = NowPlaying.shared

    var body: some View {
        HStack(spacing: 12) {
            if case .upNext(let n) = state {
                Text("\(n)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).frame(minWidth: 16)
            }
            ListenTile(initial: item.initial, symbol: state == .playing ? "waveform" : item.symbol, size: 40)
                .symbolEffect(.variableColor.iterative, isActive: state == .playing && nowPlaying.model?.session?.state == .playing)
            VStack(alignment: .leading, spacing: 2) {
                Text(state == .playing ? nowPlaying.title : item.title)
                    .font(state == .playing ? .body.weight(.semibold) : .body)
                    .lineLimit(2)
                Text(subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .opacity(isPlayed ? 0.55 : 1)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var isPlayed: Bool { if case .played = state { return true }; return false }

    private var subtitle: String {
        if case .played(let heard) = state, !heard { return item.kind + " · " + "Not finished".localized }
        return item.kind
    }

    @ViewBuilder private var trailing: some View {
        switch state {
        case .played(let heard):
            if heard { Image(systemName: "checkmark.circle.fill").foregroundStyle(.secondary).accessibilityLabel("Played") }
        case .playing:
            if let model = nowPlaying.model, let session = model.session { NowPlayingRing(model: model, session: session) }
        case .upNext(let n):
            if n == 1 {
                Text("Next").font(.caption.weight(.semibold)).foregroundStyle(Color.brand)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color.brand.opacity(0.14), in: .capsule)
            }
        }
    }
}

/// What's playing, in the queue: the time left and a ring that fills as it goes.
private struct NowPlayingRing: View {
    @ObservedObject var model: ListenModel
    @ObservedObject var session: ReadingSession

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let progress = min(max(session.position(at: context.date), 0), 1)
            HStack(spacing: 8) {
                Text(String(format: "%@ left".localized, ListenFacts.clock(ListenFacts.duration(model, session) * (1 - progress))))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                ZStack {
                    Circle().stroke(Color.primary.opacity(0.15), lineWidth: 3)
                    Circle().trim(from: 0, to: progress)
                        .stroke(Color.brand, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 22, height: 22)
            }
        }
    }
}
