import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var history: HistoryStore
    /// the page's own light or dark (the list turns dark while a stack is open)
    @Environment(\.colorScheme) private var pageScheme
    @State private var query = ""
    /// the search field is being typed in: Cancel stands where Select is
    @FocusState private var searching: Bool
    /// the days opened out of their stacks (this visit)
    /// the days opened out of their stacks (Show More), remembered across launches until Show Less
    @State private var openDays: Set<Date> = HistoryOpenDays.load()
    /// the days opened now (this run of the app): the page goes black and the other days dim for these only, not for
    /// days remembered open from before
    @State private var focusDays: Set<Date> = []
    /// a day whose cards are tucked under its top card: just opened (they slide out next) or folding back
    @State private var tucked: Date?
    /// a day whose cards are hidden: as `tucked`, but on its own timing (they show once spread out, and go before
    /// they bunch up: all at once, their texts overlapped under the top card)
    @State private var veiled: Date?
    /// each open card's height, so a tucked card slides all the way up under its day's top card
    @State private var cardHeights: [UUID: CGFloat] = [:]
    /// the card swiped open on its buttons (one at a time)
    @State private var swipeOpen: UUID?
    @State private var confirmClear = false
    @State private var copied = false
    /// which kind of entry to show (nil: all)
    @State private var filter: Dictation.Kind?
    /// Select mode (native): tick entries, then Copy, Share or Delete them together
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<UUID>()
    /// which days to show (nil: all); the custom range's sheet
    @State private var range: HistoryDateRange?
    @State private var pickingRange = false
    /// the user's groups; the one shown (nil: every entry), as well as the kind and the days
    @ObservedObject private var groups = HistoryGroups.shared
    @State private var groupFilter: UUID?
    /// the group sheet: a new group (with these entries put in it), or one being edited
    @State private var groupSheet: GroupSheetFor?
    @State private var deletingGroup: HistoryGroup?
    /// Listen's queue: swipe › Listen plays an entry, swipe › Up Next queues it; resumed from the toolbar
    @ObservedObject private var queue = ListeningQueue.shared
    private var selecting: Bool { editMode.isEditing }

    /// when a hold started select mode: the finger's release right after must not count as a tap (it would
    /// untick the entry); a time, not a flag, so a cancelled release can't swallow a later tap
    @State private var heldAt: Date?

    /// Touch and hold an entry: a crisp haptic, and select mode springs in with that entry selected.
    /// UIKit's long press (not SwiftUI's): it gives way to the list's scrolling, SwiftUI's held on to swipes.
    private func holdToSelect(_ id: UUID) {
        guard !selecting else { return }
        heldAt = Date()
        withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) {
            setSelecting(true)
            selection = [id]
        }
    }

    /// The days opened out of their stacks.
    private var stacksAllOpen: Bool { selecting || !query.isEmpty }
    /// A day's stack opened: the other days a little dimmed, so the eye stays on its cards (back as it folds).
    private func dimmed(_ day: Date) -> Bool { !stacksAllOpen && !focusDays.isEmpty && !focusDays.contains(day) }
    private static let dimming = 0.5
    /// a day's stack is open (not searching or selecting): the page black behind it
    private var focused: Bool { !stacksAllOpen && !focusDays.isEmpty }

    /// a day shown as a stack: several entries, not opened, and not searching or selecting (nothing hidden then)
    private func stacked(_ group: (day: Date, entries: [Entry])) -> Bool {
        HistoryLook.current == .cards && group.entries.count > 1 && !openDays.contains(group.day) && !stacksAllOpen
    }

    /// Opens a day's stack. The list changes at once, unanimated (an animated List crossfades the stack into the
    /// cards and fades the new rows in over the days below as they move: glitches); then the cards slide down out
    /// from under the top one.
    private func openStack(_ day: Date) {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { openDays.insert(day); tucked = day; veiled = day }
        focusDays.insert(day)
        HistoryOpenDays.save(openDays)
        DispatchQueue.main.async {
            withAnimation(.snappy(duration: 0.42)) { tucked = nil }
            withAnimation(.easeOut(duration: 0.24)) { veiled = nil }
        }
    }

    /// How far a day's nth card sits up while tucked: a short way toward the top card, not all the way under it (the
    /// cards are see-through: travelling the whole way, they showed through each other, texts overlapped).
    private func tuckOffset(_ n: Int, in entries: [Entry]) -> CGFloat {
        let above = entries.prefix(n).reduce(CGFloat(0)) { $0 + (cardHeights[$1.id] ?? 90) + 10 }
        return -min(above, 36)
    }

    /// Folds a day back: its cards slide up under the top one, then it is a stack again, the days below moving up
    /// into the room they leave (animated here: what the list fades out is already out of sight).
    private func closeStack(_ day: Date) {
        withAnimation(.easeIn(duration: 0.14)) { veiled = day }
        withAnimation(.snappy(duration: 0.3)) { tucked = day }
        // the days below start up once the cards are mostly out of sight, not after they settle (an empty pause)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            guard tucked == day else { return }
            focusDays.remove(day)
            withAnimation(.snappy(duration: 0.32)) { openDays.remove(day) } completion: {
                HistoryOpenDays.save(openDays)
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { if tucked == day { tucked = nil; veiled = nil } }
            }
        }
    }

    /// An entry in the list: its card, swipe actions and touch-and-hold (kept out of body for the type checker).
    @ViewBuilder private func listRow(_ entry: Entry, slice: CardSlice, stack: DayStack? = nil) -> some View {
        entryRow(entry, slice: slice, stack: stack)
            // swiped aside: buttons as tall as the card (Hovir's own swipe: the system's are small circles)
            .modifier(CardSwipe(id: entry.id, openID: $swipeOpen, enabled: !selecting && stack == nil,
                                leading: leadingActions(entry, stack: stack), trailing: trailingActions(entry, stack: stack),
                                debugTarget: debugSwipeTarget == entry.id))
            // its height, for tucking the cards under it: measured inside the row (on the row itself it hid the
            // row's settings from the List, which drew solid white rows)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardHeights[entry.id] = $0 }
            .historyCardRow()
            .gesture(HoldGesture { holdToSelect(entry.id) })
    }

    /// Debug builds: the card HOVIR_HISTORY_SWIPE swipes open (the first that isn't a stack, not a conversation)
    private var debugSwipeTarget: UUID? {
        #if DEBUG
        guard ProcessInfo.processInfo.environment["HOVIR_HISTORY_SWIPE"] != nil else { return nil }
        return days.first(where: { !stacked($0) })?.entries.first(where: { !$0.isConversation })?.id
        #else
        return nil
        #endif
    }

    /// Swiped left: Delete (a full swipe deletes), and in a group, out of it (the entry stays in History). A stack
    /// stands for its whole day: none.
    private func trailingActions(_ entry: Entry, stack: DayStack?) -> [CardAction] {
        guard stack == nil else { return [] }
        var actions = [CardAction(symbol: "trash.fill", title: "Delete", tint: .red) { remove([entry]) }]
        if let g = groupFilter {
            actions.append(CardAction(symbol: "folder.badge.minus", title: "Remove from Group", tint: SettingsTint.grey) {
                withAnimation(.smooth) { groups.remove([entry.id], from: g) }
            })
        }
        return actions
    }

    /// Swiped right: read it aloud from the saved text (a full swipe), put it up next, copy it. Not a conversation.
    private func leadingActions(_ entry: Entry, stack: DayStack?) -> [CardAction] {
        guard stack == nil, !entry.isConversation else { return [] }
        let item = entry.items[0]
        return [
            CardAction(symbol: "play.fill", title: "Listen", tint: .green) { NowPlaying.shared.open(.saved(item)) },
            CardAction(symbol: "text.badge.plus", title: "Up Next", tint: HistoryView.color(.article)) { queue.enqueue(.saved(item)) },
            CardAction(symbol: "doc.on.doc.fill", title: "Copy", tint: .brand) { copy(item) },
        ]
    }

    /// One entry. Selecting: the card toggles its own selection (its type icon becomes a check circle in the
    /// same place, so no card changes size and nothing moves); otherwise it opens the entry.
    @ViewBuilder private func entryRow(_ entry: Entry, slice: CardSlice, stack: DayStack? = nil) -> some View {
        let mark: Bool? = selecting ? selection.contains(entry.id) : nil
        let card = Group {
            if entry.isConversation { ConversationRow(items: entry.items, mark: mark) }
            else { HistoryRow(item: entry.items[0], mark: mark) }
        }
        // a stack's top card: a strip of its own along the bottom for "N more", apart from the entry's text
        .padding(.bottom, stack != nil ? 14 : 0)
        // a glass card, as Settings'; two panes: the entry open beside the list is tinted (as Mail marks the open
        // message)
        .historyCard(slice, open: !selecting && opened == route(entry))
        // a day's stack: this, its newest entry, on top; how many more; the rounded edges of two more under it
        // (as notifications' stacks). Drawn on the entry's own card, so stacking and opening the day move the
        // same row instead of swapping two (which the list crossfades: doubled text).
        .overlay(alignment: .bottomTrailing) {
            if let stack {
                Text(String(format: "%lld more".localized, stack.more))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                    .padding(.trailing, 14)
                    .padding(.bottom, 9)
            }
        }
        .background(alignment: .bottom) {
            if let stack {
                // whole cards of the same shape, each a step lower and narrower; only their lower lip is drawn
                // (the glass in front is see-through). They hang into the gap before the next day, so the row is
                // no taller than the open card's.
                ZStack(alignment: .bottom) {
                    ForEach((1...min(2, stack.more)).reversed(), id: \.self) { k in
                        StackedCardBehind(depth: k)
                            .padding(.horizontal, CGFloat(k) * 10)
                            .mask(alignment: .bottom) { Rectangle().frame(height: 7) }
                            .offset(y: CGFloat(k) * 7)
                    }
                }
            }
        }
        // one button in both modes (a link while browsing and a button while selecting were two different
        // views, so the switch couldn't animate): it opens the entry, or ticks it while selecting
        Button {
            if let h = heldAt, Date().timeIntervalSince(h) < 1.5 { heldAt = nil; return }
            if let stack {
                openStack(stack.day)
            } else if selecting {
                withAnimation(.snappy(duration: 0.25)) {
                    if selection.contains(entry.id) { selection.remove(entry.id) } else { selection.insert(entry.id) }
                }
            } else if twoPanes {
                opened = route(entry)
            } else {
                path.append(route(entry))
            }
        } label: { card }
        .buttonStyle(CardPressStyle(slice: slice))
        .sensoryFeedback(.selection, trigger: selection.contains(entry.id))
        .accessibilityHint(stack != nil ? Text("Shows the day's entries") : Text(""))
    }

    /// a day shown as a stack: which day, and how many entries under its top one
    private struct DayStack: Equatable { let day: Date; let more: Int }

    /// A plain dictation, or a whole translation conversation (its utterances newest first).
    private struct Entry: Identifiable {
        let id: UUID
        var items: [Dictation]
        let isConversation: Bool
        var date: Date { items[0].date }
        var kind: Dictation.Kind { isConversation ? .conversation : items[0].kind }
        func matches(_ q: String) -> Bool {
            items.contains { $0.text.localizedCaseInsensitiveContains(q) || ($0.translation?.localizedCaseInsensitiveContains(q) ?? false) }
        }
    }

    private enum Route: Hashable { case dictation(Dictation), conversation(UUID) }
    /// the open entry (rows push it themselves, so a row is the same view in both modes and can animate)
    @State private var path: [Route] = []
    /// A split screen (iPhone Duo: a fold, or the large screen on its side): the list in one pane and the entry
    /// open in the other (`opened`), in place of pushing it over the list.
    @State private var twoPanes = false
    @State private var opened: Route?

    private func route(_ entry: Entry) -> Route { entry.isConversation ? .conversation(entry.id) : .dictation(entry.items[0]) }

    @ViewBuilder private func destination(_ route: Route) -> some View {
        switch route {
        case .dictation(let item): DictationDetail(item: item)
        case .conversation(let id): ConversationDetail(session: id)
        }
    }

    /// Unfolded or turned: an entry open over the list moves beside it, and back.
    private func paneChange(_ split: ReadableLayout.Split) {
        let two = split != .single
        guard two != twoPanes else { return }
        twoPanes = two
        if two { if let last = path.last { opened = last }; path = [] }
        else if let opened { path = [opened]; self.opened = nil }
    }

    /// Opens an entry: beside the list, or over it.
    private func show(_ route: Route) { if twoPanes { opened = route } else { path = [route] } }

    /// The pane beside the list: the open entry, or a word on what goes there.
    private var detailPane: some View {
        NavigationStack {
            Group {
                if let opened {
                    destination(opened).id(opened)
                } else {
                    ContentUnavailableView {
                        Label("No Entry Open", systemImage: "text.alignleft")
                    } description: {
                        Text("Tap an entry in the list to read it here.")
                    }
                }
            }
            .settingsBackground(.grey)
        }
        // the entry was deleted: nothing open
        .onChange(of: history.items) {
            switch opened {
            case .dictation(let d) where !history.items.contains(where: { $0.id == d.id }): opened = nil
            case .conversation(let id) where !history.items.contains(where: { $0.session == id }): opened = nil
            default: break
            }
        }
    }

    /// The list, worked out once per change (items, filter, search) and kept: computed in body it was rebuilt,
    /// grouped and sorted on every redraw, e.g. when the date index fades in at the start of a fling.
    /// nil until first built: until then the list is computed in place, so the first frame already shows it
    /// (starting empty and filling in on appear made the rows slide in from the top)
    @State private var cache: (entries: [Entry], days: [(day: Date, entries: [Entry])])?
    private var entries: [Entry] { cache?.entries ?? makeEntries() }
    private var days: [(day: Date, entries: [Entry])] { cache?.days ?? Self.group(makeEntries()) }

    private static func group(_ e: [Entry]) -> [(day: Date, entries: [Entry])] {
        Dictionary(grouping: e) { Calendar.current.startOfDay(for: $0.date) }
            .map { (day: $0.key, entries: $0.value.sorted { $0.date > $1.date }) }
            .sorted { $0.day > $1.day }
    }

    private func rebuild() {
        let e = makeEntries()
        cache = (e, Self.group(e))
        // a remembered open day whose entries are all gone: forgotten (against all of History, not what's filtered)
        let all = Set(history.items.map { Calendar.current.startOfDay(for: $0.date) })
        let kept = HistoryOpenDays.kept(openDays, in: all)
        if kept != openDays, !history.items.isEmpty { openDays = kept; HistoryOpenDays.save(kept) }
        // selecting, then filtered or searched: only what's in view stays ticked (Delete mustn't reach hidden ones)
        if selecting { selection.formIntersection(e.map(\.id)) }
    }

    /// Utterances of one conversation fold into one entry, placed where its newest utterance is.
    private func makeEntries() -> [Entry] {
        var out: [Entry] = [], at: [UUID: Int] = [:]
        for d in history.items {
            if let s = d.session {
                if let i = at[s] { out[i].items.append(d) } else { at[s] = out.count; out.append(Entry(id: s, items: [d], isConversation: true)) }
            } else {
                out.append(Entry(id: d.id, items: [d], isConversation: false))
            }
        }
        if let filter { out = out.filter { $0.kind == filter } }
        if let range { out = out.filter { range.contains($0.date) } }
        if let g = groupFilter, let members = groups.group(g).map({ Set($0.members) }) { out = out.filter { members.contains($0.id) } }
        return query.isEmpty ? out : out.filter { $0.matches(query) }
    }

    #if DEBUG
    private func debugRange() async {
        switch ProcessInfo.processInfo.environment["HOVIR_HISTORY_RANGE"] {
        case "today": range = .today
        case "week": range = .week
        case "month": range = .month
        case "custom": try? await Task.sleep(for: .seconds(1)); pickingRange = true
        default: break
        }
    }

    /// HOVIR_HISTORY_OPEN=conversation: the first conversation; recording: the first entry with its recording;
    /// keyboard: the first keyboard entry; anything else: the first translated entry
    private func debugOpen() async {
        guard let open = ProcessInfo.processInfo.environment["HOVIR_HISTORY_OPEN"] else { return }
        try? await Task.sleep(for: .seconds(1))
        if open == "conversation", let e = entries.first(where: { $0.isConversation }) {
            show(.conversation(e.id))
        } else if open == "recording", let e = entries.first(where: { !$0.isConversation && $0.items[0].recording != nil }) {
            show(.dictation(e.items[0]))
        } else if open == "keyboard", let e = entries.first(where: { !$0.isConversation && $0.items[0].kind == .keyboard }) {
            show(.dictation(e.items[0]))
        } else if let e = entries.first(where: { !$0.isConversation && $0.items[0].translation != nil }) {
            show(.dictation(e.items[0]))
        }
    }
    #endif

    var body: some View {
        Panes(share: 0.42, stacks: false) { split in
            list.onChange(of: split, initial: true) { paneChange(split) }
        } secondary: {
            detailPane
        }
    }

    private var list: some View {
        NavigationStack(path: $path) {
            List {
                // search as a glass field of its own at the top, as the chips under it (the system's search bar
                // in the navigation bar was the one plain grey thing on the page)
                if !history.items.isEmpty {
                    HistorySearchField(text: $query, focused: $searching)
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 8, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                // the filter as chips at the top (one tap, always in view), not a menu behind a toolbar button; kept
                // while selecting (the list doesn't jump, and a kind can be picked to select from)
                if !history.items.isEmpty {
                    FilterChips(filter: $filter, group: $groupFilter, newGroup: { groupSheet = .new(adding: []) },
                                editGroup: { groupSheet = .edit($0) }, deleteGroup: { deletingGroup = $0 })
                        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 6, trailing: 0))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                // the days shown, while the date filter is on: tap to change, × to show every day again
                if let range {
                    RangeChip(range: range, change: { pickingRange = true }, clear: { withAnimation(.snappy) { self.range = nil } })
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 6, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                ForEach(days, id: \.day) { group in
                    Section {
                        // a day of several entries is a stack (its newest on top) until tapped, then a card each
                        // one ForEach either way: the stack is its top card's own row, so the list moves it rather
                        // than crossfading two rows (doubled text) when a day folds or opens
                        let isStack = stacked(group)
                        let dim = dimmed(group.day)
                        ForEach(Array((isStack ? Array(group.entries.prefix(1)) : group.entries).enumerated()), id: \.element.id) { n, entry in
                            listRow(entry, slice: CardSlice(n, of: group.entries.count),
                                    stack: isStack ? DayStack(day: group.day, more: group.entries.count - 1) : nil)
                                // tucked: a little up and smaller, out of sight; the cards drop in one just after another
                                .offset(y: tucked == group.day && n > 0 ? tuckOffset(n, in: group.entries) : 0)
                                .scaleEffect(tucked == group.day && n > 0 ? 0.96 : 1, anchor: .top)
                                .animation(tucked == group.day ? .snappy(duration: 0.3) : .snappy(duration: 0.38).delay(Double(min(n, 6)) * 0.035),
                                           value: tucked == group.day)
                                .opacity(veiled == group.day && n > 0 ? 0 : 1)
                                .animation(veiled == group.day ? .easeIn(duration: 0.14) : .easeOut(duration: 0.24).delay(Double(min(n, 6)) * 0.035),
                                           value: veiled == group.day)  // one after another coming in; all at once going
                                .zIndex(Double(-n))
                                .opacity(dim ? Self.dimming : 1)
                                .animation(.easeInOut(duration: 0.3), value: dim)
                        }
                    } header: {
                        // the day as Settings' headings: small capitals over its cards; an open stack folds back
                        HStack(alignment: .firstTextBaseline) {
                            Text(Self.dayTitle(group.day).uppercased())
                                .font(.caption.weight(.semibold))
                                .kerning(0.8)
                                // the system's secondary grey, as Settings' headings (.secondary came out paler in a
                                // list's header, too faint to read)
                                .foregroundStyle(Color(uiColor: .secondaryLabel))
                            Spacer()
                            if group.entries.count > 1 && openDays.contains(group.day) && !stacksAllOpen {
                                Button("Show Less") {
                                    closeStack(group.day)
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color(uiColor: .label))  // white in dark mode, black in light: not blue (.primary came out grey in the heading)
                                .buttonStyle(.plain)
                            }
                        }
                        .textCase(nil)
                        .padding(.horizontal, Space.l)
                        .padding(.top, Space.s)
                        .opacity(dimmed(group.day) ? Self.dimming : 1)
                        .animation(.easeInOut(duration: 0.3), value: dimmed(group.day))
                    }
                }
            }
                .readableColumn()  // large screens (iPhone Duo unfolded): readable width, off the fold
            // Plain list, each card drawn by its row: a swipe slides the whole card (an inset-grouped list keeps the
            // card in place and slides only its contents, clipped at its edge)
            .listStyle(.plain)
            // Settings' look: glass cards over the page's still light (grey, as Settings' main page), no separators
            .scrollContentBackground(.hidden)
            // a day's stack open: the page goes black behind the cards (its light out), the eye on that day's cards;
            // in light mode the list takes its dark look meanwhile, so the headings stay readable on the black
            .modifier(StackFocus(on: focused, page: pageScheme))
            // scrolling closes a card swiped open
            .onScrollPhaseChange { _, phase in if phase == .interacting, swipeOpen != nil { swipeOpen = nil } }
            .settingsBackground(.grey)
            .listSectionSpacing(4)
            .onAppear { if cache == nil { rebuild() } }
            .onChange(of: history.items) { rebuild() }  // in the change's own transaction: deletes still animate
            .onChange(of: query) { rebuild() }
            .onChange(of: filter) { rebuild() }
            .onChange(of: range) { rebuild() }
            .modifier(GroupChanges(owner: self))
            .navigationDestination(for: Route.self) { destination($0) }
            .overlay {
                if history.items.isEmpty {
                    ContentUnavailableView {
                        Label("No Dictations Yet", systemImage: "waveform")
                    } description: {
                        Text("What you dictate shows up here. It never leaves this iPhone.")
                    }
                } else if entries.isEmpty && !query.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else if entries.isEmpty, let g = groupFilter.flatMap(groups.group) {
                    ContentUnavailableView {
                        Label(g.name, systemImage: HistoryGroup.symbol)
                    } description: {
                        Text(filter == nil && range == nil ? "Select entries, then Add to Group." : "Nothing here with this filter.")
                    }
                } else if entries.isEmpty, let range {
                    ContentUnavailableView {
                        Label("No Entries", systemImage: "calendar")
                    } description: {
                        Text(String(format: "Nothing from %@.".localized, range.label()))
                    }
                } else if entries.isEmpty, let filter {
                    ContentUnavailableView {
                        Label(Self.emptyTitle(filter), systemImage: Self.icon(filter))
                    } description: {
                        Text(Self.emptyText(filter))
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            // while selecting, the title itself counts ("2 Selected"), like Mail and Photos: a subtitle line
            // under it pushed the whole list down
            .navigationTitle(selecting ? String(format: "%lld Selected".localized, selection.count) : "History".localized)
            #if DEBUG
            // HOVIR_HISTORY_OPEN=conversation|article: open the first such entry (simulator screenshots)
            .task { await debugOpen() }
            // HOVIR_HISTORY_RANGE=today|week|month: the date filter on; =custom: its sheet open
            .task { await debugRange() }
            // HOVIR_HISTORY_STACK=4: the first day's stack opened after 4 s, as a tap would
            .task {
                guard let v = ProcessInfo.processInfo.environment["HOVIR_HISTORY_STACK"], let s = Double(v) else { return }
                try? await Task.sleep(for: .seconds(s))
                if let day = days.first?.day { openStack(day) }
                // HOVIR_HISTORY_STACK_CLOSE=3: and folded back 3 s later, as Show Less would
                if let v = ProcessInfo.processInfo.environment["HOVIR_HISTORY_STACK_CLOSE"], let c = Double(v), let day = days.first?.day {
                    try? await Task.sleep(for: .seconds(c))
                    closeStack(day)
                }
            }
            // HOVIR_HISTORY_DELETE=5: after 5 s the second entry deleted as a swipe would (its animation, the Undo bar)
            .task {
                guard let v = ProcessInfo.processInfo.environment["HOVIR_HISTORY_DELETE"], let s = Double(v) else { return }
                try? await Task.sleep(for: .seconds(s))
                if entries.count > 1 { remove([entries[1]]) }
            }
            // HOVIR_HISTORY_SELECT=1: open in Select mode with two entries ticked (simulator screenshots)
            .task {
                // =6: after 6 s (the mini player in place first, with HOVIR_MINI)
                guard let v = ProcessInfo.processInfo.environment["HOVIR_HISTORY_SELECT"] else { return }
                try? await Task.sleep(for: .seconds(max(1, Double(v) ?? 1)))
                withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) {
                    setSelecting(true)
                    selection = Set(entries.prefix(2).map(\.id))
                }
            }
            #endif
            .toolbar {
                if selecting {
                    // Select mode: (de)select all, Done; the actions in a bottom bar where the tab bar was
                    ToolbarItem(placement: .topBarLeading) {
                        let all = Set(entries.map(\.id))
                        Button(selection == all && !all.isEmpty ? "Deselect All" : "Select All") {
                            selection = selection == all ? [] : all
                        }
                        .tint(.primary)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { endSelecting() }.fontWeight(.semibold).tint(.primary)
                    }
                    // one glass capsule in the middle (separate items float as separate circles over the rows)
                    if #available(iOS 26, *) { ToolbarSpacer(.flexible, placement: .bottomBar) }
                    ToolbarItemGroup(placement: .bottomBar) {
                        // a little air around each icon inside the one capsule
                        Button { copySelected() } label: {
                            Label("Copy", systemImage: "doc.on.doc").padding(.horizontal, 10)
                        }
                        .disabled(selection.isEmpty)
                        .tint(.primary)
                        ShareLink(item: selectedText) {
                            Label("Share", systemImage: "square.and.arrow.up").padding(.horizontal, 10)
                        }
                        .disabled(selection.isEmpty)
                        .tint(.primary)
                        groupMenu
                        Button(role: .destructive) { deleteSelected() } label: {
                            Label("Delete", systemImage: "trash").padding(.horizontal, 10)
                        }
                        .disabled(selection.isEmpty)
                        .tint(.red)
                    }
                    if #available(iOS 26, *) { ToolbarSpacer(.flexible, placement: .bottomBar) }
                } else {
                    // Up Next is waiting (nothing playing): one tap reads it on
                    if !queue.upNext.isEmpty && queue.current == nil {
                        ToolbarItem(placement: .topBarLeading) {
                            Button { queue.resume() } label: {
                                Label(String(format: "Up Next · %lld".localized, queue.upNext.count), systemImage: "play.fill")
                                    .labelStyle(.titleAndIcon)
                            }
                            .tint(.primary)
                        }
                    }
                    // which days: today, the last 7 or 30, or a range picked by hand (filled while on)
                    ToolbarItem(placement: .topBarTrailing) {
                        dateMenu
                        .tint(.primary)
                    }
                    .horizontalOnly()  // beside Select, not alone in iPhone Duo's side column
                }
                if !selecting && !history.items.isEmpty {
                    if #available(iOS 26, *) { ToolbarSpacer(.fixed, placement: .topBarTrailing) }
                    // the filter lives in the chips at the top of the list; here only Select, or while the search is
                    // typed in, Cancel in its place (as the system's search bar): the search cleared, the keyboard down
                    ToolbarItem(placement: .topBarTrailing) {
                        if searching {
                            Button("Cancel") {
                                query = ""
                                searching = false
                            }
                            .tint(.primary)
                        } else {
                            Button("Select") { withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) { setSelecting(true) } }
                                .tint(.primary)
                        }
                    }
                }
            }
            .toolbar(selecting ? .hidden : .automatic, for: .tabBar)
            // the mini player (a tab bar accessory) stays when the tab bar goes: out of the way of Delete (in
            // setSelecting, the same animation: a second one after it moved the bottom rows again, late)
            // only when it changes: each setting is a change to the player's state, which redrew the root at every
            // visit of the tab
            .onAppear { if NowPlaying.shared.makingRoom != selecting { NowPlaying.shared.makingRoom = selecting } }
            .onDisappear { if NowPlaying.shared.makingRoom { NowPlaying.shared.makingRoom = false } }
            .modifier(GroupSheets(owner: self))
            .sheet(isPresented: $pickingRange) {
                RangeSheet(range: range) { picked in withAnimation(.snappy) { range = picked } }
            }
            .confirmationDialog("Delete all dictations?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Delete All", role: .destructive) { history.clear() }
            } message: {
                Text("This can't be undone.")
            }
            .sensoryFeedback(.success, trigger: copied)
            // deleted at once, no question asked: Undo for a few seconds, then the recordings go too. Floating over the
            // list, not an inset: an inset changed the list's size as the bar came and went, and the list dropped and
            // redrew the cards at its bottom mid-animation
            .overlay(alignment: .bottom) {
                if !history.removed.isEmpty { undoBar.transition(.offset(y: 16).combined(with: .opacity)) }
            }
            .task(id: history.removed.map(\.id)) {
                guard !history.removed.isEmpty else { return }
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                withAnimation(.smooth) { history.finishRemoval() }
            }
            .onChange(of: scenePhase) { _, phase in if phase == .background { history.finishRemoval() } }
            .onDisappear { history.finishRemoval() }
        }
    }

    @Environment(\.scenePhase) private var scenePhase


    /// The group sheet and the delete-group question (kept out of `list` for the type checker).
    private struct GroupSheets: ViewModifier {
        let owner: HistoryView
        func body(content: Content) -> some View {
            content
            .sheet(item: owner.$groupSheet) { which in
                switch which {
                case .new(let adding):
                    GroupSheet { name, color in
                        guard let g = owner.groups.create(name: name, color: color) else { return }
                        if !adding.isEmpty { owner.groups.add(adding, to: g.id); owner.endSelecting() }
                    }
                case .edit(let g):
                    GroupSheet(editing: g) { name, color in owner.groups.update(g.id, name: name, color: color) }
                }
            }
            .confirmationDialog(String(format: "Delete “%@”?".localized, owner.deletingGroup?.name ?? ""),
                                isPresented: Binding(get: { owner.deletingGroup != nil }, set: { if !$0 { owner.deletingGroup = nil } }),
                                titleVisibility: .visible, presenting: owner.deletingGroup) { g in
                Button("Delete Group", role: .destructive) { withAnimation(.smooth) { owner.groups.delete(g.id) } }
            } message: { _ in
                Text("Its entries stay in History.")
            }
        }
    }

    /// Rebuilds the list when the groups or the group shown change; prunes entries deleted for good.
    private struct GroupChanges: ViewModifier {
        let owner: HistoryView
        func body(content: Content) -> some View {
            content
            .onChange(of: owner.groupFilter) { owner.rebuild() }
            .onChange(of: owner.groups.groups) {
                if let g = owner.groupFilter, owner.groups.group(g) == nil { owner.groupFilter = nil }  // the group was deleted
                owner.rebuild()
            }
            // entries deleted for good (no Undo left): let go of them in the groups
            .onChange(of: owner.history.items) { owner.pruneGroups() }
            .onChange(of: owner.history.removed.isEmpty) { owner.pruneGroups() }
        }
    }

    /// Select mode's groups: put the selected entries into a group (or a new one); in a group, take them out of it.
    private var groupMenu: some View {
        Menu {
            if let g = groupFilter.flatMap(groups.group) {
                Button(String(format: "Remove from “%@”".localized, g.name), systemImage: "folder.badge.minus") {
                    withAnimation(.smooth) { groups.remove(selection, from: g.id) }
                    endSelecting()
                }
                Divider()
            }
            ForEach(groups.groups) { g in
                Button(g.name, systemImage: "folder") {
                    groups.add(selectedEntries.map(\.id), to: g.id)
                    endSelecting()
                }
            }
            Divider()
            Button("New Group…", systemImage: "folder.badge.plus") { groupSheet = .new(adding: selectedEntries.map(\.id)) }
        } label: {
            Label("Add to Group", systemImage: "folder.badge.plus").padding(.horizontal, 10)
        }
        .disabled(selection.isEmpty)
        .tint(.primary)
    }

    /// what the group sheet is for
    private enum GroupSheetFor: Identifiable {
        case new(adding: [UUID]), edit(HistoryGroup)
        var id: String {
            switch self { case .new: "new"; case .edit(let g): g.id.uuidString }
        }
    }

    /// Entries deleted for good leave their groups (not while their deletion can still be undone).
    private func pruneGroups() {
        guard history.removed.isEmpty, !groups.groups.isEmpty else { return }
        groups.prune(keeping: Set(history.items.flatMap { [$0.id] + ($0.session.map { [$0] } ?? []) }))
    }

    /// The date filter's menu: any time, today, the last 7 or 30 days, or a range picked by hand.
    private var dateMenu: some View {
                Menu {
                    Picker("Filter by Date", selection: Binding(get: { range.map(RangeKind.init) ?? .any },
                                                                set: { pick($0) })) {
                        Text("Any Time").tag(RangeKind.any)
                        Text("Today").tag(RangeKind.today)
                        Text("Last 7 Days").tag(RangeKind.week)
                        Text("Last 30 Days").tag(RangeKind.month)
                    }
                    Button("Custom Range…", systemImage: "calendar") { pickingRange = true }
                } label: {
                    Label("Filter by Date", systemImage: range == nil ? "line.3.horizontal.decrease.circle"
                                                                       : "line.3.horizontal.decrease.circle.fill")
                }
    }

    /// the date menu's choices (a custom range is its own sheet)
    private enum RangeKind: Hashable {
        case any, today, week, month, custom
        init(_ r: HistoryDateRange) {
            switch r {
            case .today: self = .today
            case .week: self = .week
            case .month: self = .month
            case .custom: self = .custom
            }
        }
    }

    private func pick(_ k: RangeKind) {
        withAnimation(.snappy) {
            switch k {
            case .any: range = nil
            case .today: range = .today
            case .week: range = .week
            case .month: range = .month
            case .custom: pickingRange = true
            }
        }
    }

    private var undoBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "trash").foregroundStyle(.secondary)
            Text(history.removed.count == 1 && history.removed[0].session == nil
                 ? "Entry deleted".localized
                 : String(format: "Deleted: %lld".localized, removedEntries))
                .lineLimit(1)
            Spacer(minLength: 8)
            Button("Undo") { withAnimation(.smooth) { history.undoRemoval() } }
                .fontWeight(.semibold)
                .foregroundStyle(Color.brand)
        }
        .padding(.leading, 18).padding(.trailing, 20)
        .frame(height: 50)
        .glass(in: Capsule())
        .padding(.horizontal, 16).padding(.bottom, 8)
    }

    /// what was deleted, counted as the list shows it (a conversation is one entry)
    private var removedEntries: Int {
        Set(history.removed.map { $0.session ?? $0.id }).count
    }

    private func remove(_ entries: [Entry]) {
        withAnimation(.smooth) { history.remove(Set(entries.flatMap(\.items).map(\.id))) }
    }

    // MARK: selection

    private var selectedEntries: [Entry] { entries.filter { selection.contains($0.id) } }

    /// The selected entries as text, newest first: a dictation's text, a conversation's phrases and translations.
    private var selectedText: String {
        selectedEntries.map { e in
            e.isConversation ? ConversationDetail.transcript(e.items.reversed()) : e.items[0].text
        }.joined(separator: "\n\n")
    }

    private func copySelected() {
        UIPasteboard.general.string = selectedText
        copied.toggle()
        endSelecting()
    }

    private func deleteSelected() {
        remove(selectedEntries)
        endSelecting()
    }

    /// Select mode on or off, and the mini player out of its way, in the caller's one animation.
    private func setSelecting(_ on: Bool) {
        editMode = on ? .active : .inactive
        NowPlaying.shared.makingRoom = on
    }

    private func endSelecting() {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) {
            setSelecting(false)
            selection = []
        }
    }

    private func copy(_ item: Dictation) {
        UIPasteboard.general.string = item.text
        copied.toggle()
    }

    // MARK: kinds

    static func icon(_ k: Dictation.Kind) -> String {
        switch k {
        case .voiceNote: "mic.fill"
        case .keyboard: "keyboard.fill"
        case .conversation: "bubble.left.and.text.bubble.right.fill"
        case .article: "doc.text.fill"
        }
    }

    /// Each kind its own colour, so the list reads at a glance: voice notes blue, keyboard amber, translation green.
    static func color(_ k: Dictation.Kind) -> Color {
        switch k {
        // bright on black, deeper on white (pale amber and green wash out on a white page)
        case .voiceNote: Color.brand                                  // #4D9FFF / #0057B7
        case .keyboard: Color.dynamic(light: 0xC2410C, dark: 0xFFB547)   // amber
        case .conversation: Color.dynamic(light: 0x1F8A3B, dark: 0x30D158) // green
        case .article: Color.dynamic(light: 0x7C3AED, dark: 0xB794F6)      // violet
        }
    }

    /// A kind's icon colour, from Settings' bright set: white symbols on these circles.
    static func tint(_ k: Dictation.Kind) -> Color {
        switch k {
        case .voiceNote: SettingsTint.blue
        case .keyboard: SettingsTint.amber
        case .conversation: SettingsTint.green
        case .article: SettingsTint.violet
        }
    }

    /// A kind's light behind its open entry (Settings' area colours)
    static func area(_ k: Dictation.Kind) -> SettingsBackdrop.Tint {
        switch k {
        case .voiceNote: .blue
        case .keyboard: .amber
        case .conversation: .green
        case .article: .violet
        }
    }

    /// "bbc.com" from a link
    static func site(_ url: URL) -> String? {
        url.host().map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 }
    }

    static func name(_ k: Dictation.Kind) -> String {
        switch k {
        case .voiceNote: "Voice Note".localized
        case .keyboard: "Keyboard".localized
        case .conversation: "Conversation".localized
        case .article: "Article".localized
        }
    }

    private static func emptyTitle(_ k: Dictation.Kind) -> String {
        switch k {
        case .voiceNote: "No Voice Notes".localized
        case .keyboard: "No Input History".localized
        case .conversation: "No Conversations".localized
        case .article: "No Articles".localized
        }
    }

    private static func emptyText(_ k: Dictation.Kind) -> String {
        switch k {
        case .voiceNote: "What you dictate in Hovir shows up here.".localized
        case .keyboard: "What you dictate with the Hovir keyboard in other apps shows up here.".localized
        case .conversation: "Turn on translation in Dictate to have a conversation.".localized
        case .article: "Share a web page to Hovir to listen to it, then save it.".localized
        }
    }

    static func dayTitle(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Today".localized }
        if cal.isDateInYesterday(day) { return "Yesterday".localized }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}

private struct HistoryRow: View {
    let item: Dictation
    /// selecting: whether it is ticked (nil: not selecting)
    var mark: Bool? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            KindBadge(kind: item.kind, mark: mark)
            VStack(alignment: .leading, spacing: 4) {
                // what was said (never its translation), up to two lines, its time on the right like Mail
                EntryHeadline(text: item.text, date: item.date)
                // one quiet line, the same in every row: which language · how long (an article: its site)
                HStack(spacing: 8) {
                    MetaLine(date: item.date,
                             language: item.lang.isEmpty ? nil : Bridge.shortName(item.lang),
                             detail: item.url.flatMap(HistoryView.site)
                                ?? (item.duration > 0  // text with no recording (shared text, an article): no "0s"
                                    ? Duration.seconds(item.duration).formatted(.units(allowed: [.minutes, .seconds], width: .narrow))
                                    : nil),
                             recorded: item.recording != nil)
                    GroupDots(entry: item.id)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityHint(HistoryView.name(item.kind))
    }
}

/// A row's quiet bottom line, identical in shape for every kind of entry: time · language · detail. An entry that
/// kept its recording (a voice memo, a keyboard recording) has a waveform before its length, so it's told apart
/// from a dictation of the same kind without one.
struct MetaLine: View {
    let date: Date
    let language: String?
    let detail: String?
    var recorded = false

    var body: some View {
        // the time is on the first line (EntryHeadline); here only language and length
        Self.line(language: language, detail: detail, recorded: recorded)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    static func line(language: String?, detail: String?, recorded: Bool) -> Text {
        let mark = Text(Image(systemName: "waveform")).accessibilityLabel("Recording".localized)
        let tail = recorded ? (detail.map { mark + Text(" \($0)") } ?? mark) : detail.map { Text($0) }
        return [language.map { Text($0) }, tail].compactMap { $0 }
            .reduce(nil as Text?) { line, part in line.map { $0 + Text("  ·  ") + part } ?? part } ?? Text("")
    }
}

extension Color {
    /// History's page: pure black in dark mode, pure white in light mode (no grey grouped background)
    static let page = Color(uiColor: .systemBackground)
}

/// All · Voice · Keyboard · Translation · Articles, as a row of chips: the chosen one solid, the others glass
/// capsules; each kind's symbol in its colour, the same as in the rows below.
/// A chip's hold, as UIKit's long press: fires after 0.35 s still, then reports how far the finger has moved sideways,
/// and when it lets go (ended or cancelled alike: a cancelled hold must let the chip go too). A touch that moves
/// before it fires isn't its, and scrolls the row.
private struct ChipHold: UIGestureRecognizerRepresentable {
    let began: () -> Void
    let moved: (CGFloat) -> Void
    let ended: () -> Void

    final class Coordinator { var startX: CGFloat = 0 }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let g = UILongPressGestureRecognizer()
        g.minimumPressDuration = 0.35
        return g
    }

    func handleUIGestureRecognizerAction(_ g: UILongPressGestureRecognizer, context: Context) {
        let x = context.converter.location(in: .global).x
        switch g.state {
        case .began:
            context.coordinator.startX = x
            began()
        case .changed: moved(x - context.coordinator.startX)
        case .ended, .cancelled, .failed: ended()
        default: break
        }
    }
}

private struct FilterChips: View {
    @Binding var filter: Dictation.Kind?
    /// the user's groups follow the kinds in the same line, then New Group (+)
    @Binding var group: UUID?
    let newGroup: () -> Void
    let editGroup: (HistoryGroup) -> Void
    let deleteGroup: (HistoryGroup) -> Void
    /// the kinds' order, as arranged by dragging (KindChipOrder)
    @AppStorage("historyKindOrder") private var savedOrder = ""
    /// the kind chip held and being slid, the order as it goes, and where the finger is (its middle)
    @State private var held: Dictation.Kind?
    @State private var liveOrder: [Dictation.Kind]?
    @State private var heldX: CGFloat = 0
    @State private var heldStart: CGFloat = 0
    /// each kind chip's middle, measured while none is held, and its width
    @State private var mids: [Dictation.Kind: CGFloat] = [:]
    @State private var widths: [Dictation.Kind: CGFloat] = [:]
    /// where the first kind chip starts, taken as one is picked up
    @State private var rowStart: CGFloat = 0
    /// a chip was just held: its button's tap on letting go doesn't choose it
    @State private var justHeld = false

    var body: some View {
        // one line: when it doesn't fit, it scrolls sideways (every chip keeps its name)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chips
                GroupChips(selected: $group, new: newGroup, edit: editGroup, delete: deleteGroup)
            }
            .padding(.horizontal, 16)
            .fixedSize()
        }
        .scrollClipDisabled()
        // cut at the list's sides (on a phone, the screen's), not above and below: on iPhone Duo's cover
        // screen the chips ran on under the status column beside the list
        .mask { Rectangle().padding(.vertical, -20) }
        .sensoryFeedback(.selection, trigger: filter)
    }

    private var chips: some View {
        HStack(spacing: 6) {
            chip("All", icon: nil, kind: nil)
            // the kinds in the user's order: held, a chip lifts; slid sideways, the others make room
            ForEach(liveOrder ?? KindChipOrder.decode(savedOrder), id: \.self) { k in
                movable(chip(Self.title(k), icon: HistoryView.icon(k), kind: k), k)
            }
        }
        .coordinateSpace(.named("kindChips"))
        .sensoryFeedback(.impact(weight: .medium), trigger: held) { _, new in new != nil }
        .sensoryFeedback(.selection, trigger: liveOrder)
    }

    private static func title(_ k: Dictation.Kind) -> LocalizedStringKey {
        switch k {
        case .article: "Articles"
        case .keyboard: "Keyboard"
        case .conversation: "Translation"
        case .voiceNote: "Voice"
        }
    }

    private func move(_ k: Dictation.Kind, to t: Dictation.Kind) {
        withAnimation(.snappy) { savedOrder = KindChipOrder.encode(KindChipOrder.move(k, to: t, in: KindChipOrder.decode(savedOrder))) }
    }

    /// A kind chip that can be held and slid to another place, as icons on the home screen: held, it lifts; slid,
    /// it passes the chips whose middle the finger crosses, they making room; let go, the order is kept. (SwiftUI's
    /// drag and drop never started here, inside the list.) VoiceOver: Move Left / Right.
    private func movable(_ chip: some View, _ k: Dictation.Kind) -> some View {
        let order = KindChipOrder.decode(savedOrder), i = order.firstIndex(of: k) ?? 0
        let lifted = held == k
        return chip
                        // measured only while none is held: a held chip's own shift showed in its measure, which shifted it
            // further, measure after measure, until the app hung
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("kindChips")) } action: { f in
                widths[k] = f.width
                if held == nil { mids[k] = f.midX }
            }
            // under the finger: from where its place in the order is to where the finger has taken it
            .offset(x: lifted ? heldX - (slots(liveOrder ?? order)[k] ?? heldX) : 0)
            .scaleEffect(lifted ? 1.1 : 1)
            .shadow(color: .black.opacity(lifted ? 0.18 : 0), radius: 8, y: 3)
            .animation(.snappy(duration: 0.2), value: lifted)
            .zIndex(lifted ? 1 : 0)
            // the others glide aside as it passes; the held one goes nowhere but under the finger (its slot animated
            // as well, it lagged behind the finger and wobbled at every pass)
            .animation(lifted ? nil : .snappy(duration: 0.25), value: liveOrder)
            // UIKit's long press, not SwiftUI's: it lets go of a touch that moves before it fires, so the row still
            // scrolls sideways (SwiftUI's press-then-drag claimed every touch on a chip)
            // beside the chip's tap gesture (on a Button it never fired: the button's tap came first)
            .gesture(ChipHold(
                began: {
                    justHeld = true
                    rowStart = order.compactMap { k in mids[k].map { $0 - (widths[k] ?? 0) / 2 } }.min() ?? 0
                    // its place as worked out, so it doesn't jump when lifted (measured, it was a few points off)
                    heldStart = KindChipOrder.middles(order, widths: widths, start: rowStart, spacing: 6)[k] ?? 0
                    heldX = heldStart
                    liveOrder = order
                    held = k
                },
                moved: { dx in
                    guard held == k, let live = liveOrder else { return }
                    heldX = heldStart + dx
                    let next = KindChipOrder.dragged(k, to: heldX, mids: slots(live), in: live)
                    if next != live { liveOrder = next }
                },
                ended: { drop() }))
            .accessibilityAction(named: "Move Left") { if i > 0 { move(k, to: order[i - 1]) } }
            .accessibilityAction(named: "Move Right") { if i + 1 < order.count { move(k, to: order[i + 1]) } }
    }

    /// Each kind chip's middle with the chips in `order`: worked out from their widths, never measured mid-hold.
    private func slots(_ order: [Dictation.Kind]) -> [Dictation.Kind: CGFloat] {
        KindChipOrder.middles(order, widths: widths, start: rowStart, spacing: 6)  // the row's spacing
    }

    /// Let go: the order kept, the chip settling into its place.
    private func drop() {
        guard held != nil else { return }
        withAnimation(.snappy(duration: 0.25)) {
            if let liveOrder { savedOrder = KindChipOrder.encode(liveOrder) }
            liveOrder = nil
            held = nil
        }
        // the chip's own tap comes with letting go: not a choice
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { justHeld = false }
    }

    private func chip(_ title: LocalizedStringKey, icon: String?, kind: Dictation.Kind?) -> some View {
        // All: nothing filtered, no kind and no group (it clears both)
        let on = kind == nil ? filter == nil && group == nil : filter == kind
        let choose = {
            if justHeld { return }  // it was held to be moved, not tapped
            withAnimation(.snappy(duration: 0.25)) {
                filter = kind
                if kind == nil { group = nil }
            }
        }
        // a tap gesture, not a Button: a Button's tap kept the hold (ChipHold) from ever firing
        return HStack(spacing: 5) {
                if let icon, let kind {
                    Image(systemName: icon)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(on ? Color.page : HistoryView.tint(kind))
                }
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(on ? Color.page : Color(uiColor: .label))
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            // glass, as Settings' cards; the chosen one solid
            .background(on ? Color(uiColor: .label) : .clear, in: .capsule)
            .glass(in: Capsule())
            .contentShape(Capsule())
            .onTapGesture(perform: choose)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default, choose)
    }
}

/// The user's groups as chips, after the kinds in their line: each its folder in its colour, its name and how many
/// entries; a tap shows only that group and another shows everything again. A long tap picks a chip up: dragged onto
/// another chip it takes that place; let go without moving, Edit and Delete Group. Last, New Group.
private struct GroupChips: View {
    @Binding var selected: UUID?
    let new: () -> Void
    let edit: (HistoryGroup) -> Void
    let delete: (HistoryGroup) -> Void
    @ObservedObject private var groups = HistoryGroups.shared
    @EnvironmentObject private var history: HistoryStore
    /// the chip a dragged one is over
    @State private var target: UUID?

    var body: some View {
        HStack(spacing: 6) {
            ForEach(groups.groups) { chip($0) }
            Button(action: new) {
                Label("New Group", systemImage: "plus")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(groups.groups.isEmpty ? Color(uiColor: .label) : .secondary)
                    .labelStyle(GroupAddLabel(iconOnly: !groups.groups.isEmpty))
                    .padding(.horizontal, 12)
                    .frame(minWidth: 32, minHeight: 32)
                    .glass(in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New Group")
        }
        .sensoryFeedback(.selection, trigger: selected)
        .sensoryFeedback(.impact(weight: .light), trigger: target) { _, new in new != nil }
    }

    /// how many of its entries are still in History
    private func count(_ g: HistoryGroup) -> Int {
        let ids = Set(history.items.flatMap { [$0.id] + ($0.session.map { [$0] } ?? []) })
        return g.members.filter(ids.contains).count
    }

    private func label(_ g: HistoryGroup, on: Bool) -> some View {
        HStack(spacing: 5) {
                Image(systemName: HistoryGroup.symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(on ? .white : g.color.color)
                Text(g.name)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(on ? .white : Color(uiColor: .label))
                    .lineLimit(1)
                Text("\(count(g))")
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(on ? .white.opacity(0.8) : .secondary)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            // glass; the one shown filled with its colour
            .background(on ? g.color.color : .clear, in: .capsule)
            .glass(in: Capsule())
    }

    private func chip(_ g: HistoryGroup) -> some View {
        let on = selected == g.id
        return Button {
            withAnimation(.snappy(duration: 0.25)) { selected = on ? nil : g.id }
        } label: {
            label(g, on: on)
        }
        .buttonStyle(.plain)
        // the chip it's dragged over makes room (a little larger), as a home screen icon does
        .scaleEffect(target == g.id ? 1.08 : 1)
        .animation(.snappy(duration: 0.2), value: target)
        .contextMenu {
            Button("Edit", systemImage: "pencil") { edit(g) }
            Button("Delete Group", systemImage: "trash", role: .destructive) { delete(g) }
        }
        .draggable(g.id.uuidString) { label(g, on: false).padding(4) }
        .dropDestination(for: String.self) { items, _ in
            guard let id = items.first.flatMap(UUID.init(uuidString:)) else { return false }
            withAnimation(.snappy) { groups.move(id, to: g.id) }
            return true
        } isTargeted: { over in
            if over { target = g.id } else if target == g.id { target = nil }
        }
        .accessibilityLabel(g.name)
        .accessibilityValue("\(count(g))")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// New Group: its name while there are no groups yet, then just the plus (the groups come first).
private struct GroupAddLabel: LabelStyle {
    let iconOnly: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.font(.caption.weight(.bold))
            if !iconOnly { configuration.title }
        }
    }
}

/// A row's first lines: what was said, in two lines always (room kept for the second when it's short, so every row
/// is the same height, as Mail's), with its time on the right, on the first line's baseline, like Mail and Messages.
struct EntryHeadline: View {
    let text: String
    let date: Date
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            // a memo's paragraphs run on in the list: no blank line eating one of its two
            Text(text.replacingOccurrences(of: "\n\n", with: " "))
                .font(.body)  // 17 pt, as Settings' rows (15 pt read small on the glass cards)
                .lineLimit(2, reservesSpace: true)
                // Select mode narrows the row and a two-line headline wraps differently: crossfaded, not animated
                // line by line (words flew between the lines)
                .contentTransition(.opacity)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(date.formatted(.dateTime.hour().minute()))
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}

/// The entry's kind at a glance: its symbol, white on a circle of its colour, as Settings' icons.
struct KindBadge: View {
    let kind: Dictation.Kind
    /// selecting: a check circle before the badge, the kind's symbol kept beside it (nil: not selecting)
    var mark: Bool? = nil
    var body: some View {
        HStack(spacing: 0) {
            // always in the layout, its width animated from nothing: the row's text slides over smoothly as the
            // circle grows in (inserted as a view, the text jumped)
            Image(systemName: mark == true ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 24, weight: .regular))
                .foregroundStyle(mark == true ? Color.brand : Color.secondary)
                .contentTransition(.symbolEffect(.replace.offUp))
                .frame(width: 28, height: 32)
                .scaleEffect(mark == nil ? 0.4 : 1)
                .opacity(mark == nil ? 0 : 1)
                .frame(width: mark == nil ? 0 : 38, alignment: .leading)
                .clipped()
            // the kind's symbol, white on a circle of its colour (Settings' icons), there while selecting too
            SettingsGlyph(symbol: HistoryView.icon(kind), color: HistoryView.tint(kind))
        }
        .accessibilityHidden(true)
    }
}

/// Where a row sits in its day's card: the first rounds the top corners, the last the bottom ones, one alone all
/// four. Each row draws only its slice (a list row each, so the list stays lazy however long History grows), and the
/// slices meet into one glass card per day, as Settings' sections.
enum CardSlice: Equatable {
    case only, first, middle, last

    init(_ index: Int, of count: Int) {
        if HistoryLook.current == .cards { self = .only; return }
        self = count == 1 ? .only : index == 0 ? .first : index == count - 1 ? .last : .middle
    }

    var shape: UnevenRoundedRectangle {
        let r = Radius.surface, top = self == .only || self == .first, bottom = self == .only || self == .last
        return UnevenRoundedRectangle(topLeadingRadius: top ? r : 0, bottomLeadingRadius: bottom ? r : 0,
                                      bottomTrailingRadius: bottom ? r : 0, topTrailingRadius: top ? r : 0,
                                      style: .continuous)
    }

    /// a line above it, as between Settings' rows (not above a card's first row)
    var dividerAbove: Bool { self == .middle || self == .last }
    var joinedAbove: Bool { self == .middle || self == .last }
    var joinedBelow: Bool { self == .first || self == .middle }

    /// how far a slice's glass runs past a join (cut off there)
    static let overlap: CGFloat = 32

    /// the glass's shape: rounded only at the card's real corners (its joins lie beyond the row, cut off)
    var extendedShape: UnevenRoundedRectangle { shape }
}

private extension View {
    /// An entry as its slice of the day's glass card. open: the entry open beside the list (two panes), tinted.
    func historyCard(_ slice: CardSlice, open: Bool = false) -> some View {
        self.frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(slice.shape)  // the whole row is tappable, not just the text
            // the glass runs on past a join and is cut off there: a glass shape's own rim and shadow would draw a
            // line at every join; this way only the card's real edges have them
            .background {
                DayCardSurface(shape: slice.extendedShape, open: open)
                    .padding(.top, slice.joinedAbove ? -CardSlice.overlap : 0)
                    .padding(.bottom, slice.joinedBelow ? -CardSlice.overlap : 0)
            }
            .mask { Rectangle().padding(.horizontal, -24).padding(.top, slice.joinedAbove ? 0 : -24).padding(.bottom, slice.joinedBelow ? 0 : -24) }
            .overlay(alignment: .top) {
                if slice.dividerAbove { Divider().padding(.leading, 58) }
            }
    }

    /// The row around a card: no background, separator or system chevron of its own; the page's margins, a little
    /// air between cards.
    @ViewBuilder func historyCardRow() -> some View {
        let row = self
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: HistoryLook.current == .cards ? 10 : 0, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        if #available(iOS 26, *) { row.navigationLinkIndicatorVisibility(.hidden) } else { row }
    }

    /// iOS 26, while selecting: "3 Selected" under the title
    @ViewBuilder func navigationSubtitleCount(_ n: Int?) -> some View {
        if #available(iOS 26, *), let n { self.navigationSubtitle(String(format: "%lld Selected".localized, n)) } else { self }
    }

}

/// How History's list is drawn: `cards` (shipping: a card per entry, Liquid Glass, a day stacked until tapped).
/// The others are design previews in Debug builds only (HOVIR_HISTORY_LOOK=glass / grouped / plain).
/// A day's stack open: the page's light goes out slowly (a second to black), back quicker as it folds; the list in
/// its dark look meanwhile, from halfway through the fade (light mode's dark headings would vanish on the black).
private struct StackFocus: ViewModifier {
    let on: Bool
    let page: ColorScheme
    @State private var black = false
    @State private var dark = false

    func body(content: Content) -> some View {
        content
            .background { Color.black.opacity(black ? 1 : 0).ignoresSafeArea() }
            .environment(\.colorScheme, dark ? .dark : page)
            .toolbarColorScheme(dark ? .dark : nil, for: .navigationBar)
            .task(id: on) {
                if on {
                    withAnimation(.easeInOut(duration: 1)) { black = true }
                    try? await Task.sleep(for: .milliseconds(500))
                    if !Task.isCancelled { dark = true }
                } else {
                    dark = false
                    withAnimation(.easeInOut(duration: 0.3)) { black = false }
                }
            }
    }
}

/// The days History shows opened out of their stacks (Show More), remembered across launches: each day's start as a
/// number of seconds, in the app's defaults.
enum HistoryOpenDays {
    static let key = "historyOpenDays"

    static func load(from d: UserDefaults = .standard) -> Set<Date> {
        Set((d.array(forKey: key) as? [Double] ?? []).map(Date.init(timeIntervalSinceReferenceDate:)))
    }

    static func save(_ days: Set<Date>, to d: UserDefaults = .standard) {
        d.set(days.map(\.timeIntervalSinceReferenceDate).sorted(), forKey: key)
    }

    /// those still in History
    static func kept(_ days: Set<Date>, in present: Set<Date>) -> Set<Date> { days.intersection(present) }
}

enum HistoryLook: String {
    case glass, grouped, plain, cards
    static let current: HistoryLook = {
        #if DEBUG
        if let v = ProcessInfo.processInfo.environment["HOVIR_HISTORY_LOOK"], let look = HistoryLook(rawValue: v) { return look }
        #endif
        return .cards
    }()
}

/// A slice of a day's card. Not Liquid Glass itself: each glass element sets its own brightness from what's behind
/// it, so the slices came out in steps of different shades with a notch in the rim at every join (a material's blur
/// stopped at each row's edge too). A see-through fill lets the page's light through pixel by pixel, so the slices
/// meet without a seam; a thin rim and a soft shadow give it glass's edge.
private struct DayCardSurface: View {
    let shape: UnevenRoundedRectangle
    let open: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        switch HistoryLook.current {
        case .grouped:
            // Liquid Glass lite; its shadow and rim cut off at the joins with the card's other rows
            LiteGlass(shape: shape, tint: open ? Color.brand.opacity(0.22) : nil)
        case .plain: Color.clear
        case .cards:
            // real Liquid Glass over the page's light, as Settings' cards
            Color.clear.glass(in: shape, tint: open ? Color.brand.opacity(0.22) : nil)
        case .glass: glassLike
        }
    }

    @ViewBuilder private var glassLike: some View {
        let dark = scheme == .dark
        // Settings' glass cards as measured on screen: grey 42 on black (dark), near-white (light)
        shape.fill(dark ? Color.white.opacity(0.12) : Color.white.opacity(0.82))
            .overlay { if open { shape.fill(Color.brand.opacity(0.22)) } }
            .overlay {
                // glass's rim: a hairline, lit from the top
                shape.strokeBorder(
                    LinearGradient(colors: dark ? [.white.opacity(0.2), .white.opacity(0.07)] : [.black.opacity(0.05), .black.opacity(0.09)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
            }
            .shadow(color: .black.opacity(dark ? 0.3 : 0.06), radius: 10, y: 3)
    }
}

/// A history row's tap: shaded while pressed, as Settings' rows.
/// A button's press is cancelled the moment the list starts scrolling, so this never fights a swipe.
private struct CardPressStyle: ButtonStyle {
    let slice: CardSlice
    func makeBody(configuration: Configuration) -> some View {
        // shaded, as Settings' rows (a row shrinking would open a gap in its day's card)
        configuration.label
            .overlay(Color.primary.opacity(configuration.isPressed ? 0.08 : 0), in: slice.shape)
            .animation(configuration.isPressed ? nil : .easeOut(duration: 0.3), value: configuration.isPressed)
    }
}

/// UIKit's long press as a SwiftUI gesture: it fails as soon as the finger moves (so the list scrolls).
private struct HoldGesture: UIGestureRecognizerRepresentable {
    let action: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let r = UILongPressGestureRecognizer()
        r.minimumPressDuration = 0.45
        r.allowableMovement = 10
        r.cancelsTouchesInView = false  // the card's own press (sink) keeps running
        r.delegate = context.coordinator
        context.coordinator.haptic.prepare()
        return r
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    /// Recognizes alongside the card's button and the list (otherwise the button's touch won and the hold
    /// never fired); it still fails as soon as the finger moves, so scrolling is unaffected.
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let haptic = UIImpactFeedbackGenerator(style: .rigid)
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    func handleUIGestureRecognizerAction(_ r: UILongPressGestureRecognizer, context: Context) {
        guard r.state == .began else { return }
        // the haptic straight from UIKit, at the moment the hold is recognized (SwiftUI's sensoryFeedback
        // on a counter didn't fire from here)
        context.coordinator.haptic.impactOccurred(intensity: 0.9)
        action()
    }
}

/// A swipe action as a large icon only (its title is kept for VoiceOver).
struct SwipeIcon: View {
    let symbol: String
    let title: String
    init(_ symbol: String, _ title: String) { self.symbol = symbol; self.title = title }
    var body: some View {
        Label(title.localized, systemImage: symbol)
            .labelStyle(.iconOnly)
            .font(.title.weight(.semibold))
    }
}

/// The date filter while it's on, above the list: the days, a tap to change them, × to show every day again.
/// History's search: a Liquid Glass field (magnifier, text, clear), in the list above the filter chips. While it's
/// typed in, the toolbar's Cancel (in Select's place) leaves the search.
private struct HistorySearchField: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding

    var body: some View {
        field
        #if DEBUG
        // HOVIR_HISTORY_SEARCH=2: the field tapped after 2 s (its Cancel and the keyboard, to screenshot)
        .task {
            guard let s = ProcessInfo.processInfo.environment["HOVIR_HISTORY_SEARCH"], let delay = Double(s) else { return }
            try? await Task.sleep(for: .seconds(delay))
            focused.wrappedValue = true
        }
        #endif
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search dictations", text: $text)
                .focused(focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .contentShape(Capsule())
        .onTapGesture { focused.wrappedValue = true }
        .glass(in: Capsule(), interactive: true)  // real Liquid Glass, as the toolbar's buttons
    }
}

private struct RangeChip: View {
    let range: HistoryDateRange
    let change: () -> Void
    let clear: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: change) {
                Label(range.label(), systemImage: "calendar")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(uiColor: .label))
            }
            .buttonStyle(.plain)
            Button(action: clear) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Clear")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: 32)
        .glass(in: Capsule(), tint: Color.brand.opacity(0.2))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Two days picked by hand, from and to, in Settings' look (a card of rows); Apply shows the entries between them.
private struct RangeSheet: View {
    let apply: (HistoryDateRange) -> Void
    @State private var from: Date
    @State private var to: Date
    @Environment(\.dismiss) private var dismiss

    init(range: HistoryDateRange?, apply: @escaping (HistoryDateRange) -> Void) {
        self.apply = apply
        let i = (range ?? .week).interval()
        _from = State(initialValue: i.start)
        _to = State(initialValue: i.end.addingTimeInterval(-1))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: Space.l) {
                SettingsCard {
                    row("From", symbol: "calendar", date: $from)
                    SettingsDivider()
                    row("To", symbol: "calendar", date: $to)
                }
                Spacer(minLength: 0)
            }
            .padding(Space.l)
            .navigationTitle("Filter by Date")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") { apply(.custom(from: from, to: to)); dismiss() }.fontWeight(.semibold)
                }
            }
        }
        .tint(.primary)
        .presentationDetents([.height(260)])
    }

    private func row(_ title: String, symbol: String, date: Binding<Date>) -> some View {
        HStack(spacing: 14) {
            SettingsRowLabel(title: title, symbol: symbol, color: SettingsTint.grey)
            Spacer(minLength: Space.s)
            DatePicker(title.localized, selection: date, in: ...Date(), displayedComponents: .date)
                .labelsHidden()
        }
        .settingsRow()
    }
}

/// A card behind the top one in a day's stack: the card's own shape, a soft fill a little greyer the further back.
/// No outline: a rim drew sharp thin lines.
private struct StackedCardBehind: View {
    let depth: Int
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = CardSlice.only.shape, dark = scheme == .dark
        // glass too, as the card on top (in light mode a white fill was lost on the page under the glass); each
        // further one fainter
        Color.clear.glass(in: shape)
            .opacity(dark ? 0.9 - 0.25 * Double(depth) : 1 - 0.2 * Double(depth))
    }
}
