import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var history: HistoryStore
    @State private var query = ""
    @State private var confirmClear = false
    @State private var copied = false
    /// which kind of entry to show (nil: all)
    @State private var filter: Dictation.Kind?
    /// Select mode (native): tick entries, then Copy, Share or Delete them together
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<UUID>()
    @State private var confirmDeleteSelected = false
    /// the Files picker for an audio file to transcribe
    @State private var importing = false
    /// an entry being read aloud (swipe › Listen)
    @State private var listenItem: Dictation?
    /// the right-edge date index: shown while the list moves fast, hidden 1.5 s after it stops
    @State private var showIndex = false
    @State private var hideIndex: Task<Void, Never>?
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
            editMode = .active
            selection = [id]
        }
    }

    /// An entry in the list: its card, swipe actions and touch-and-hold (kept out of body for the type checker).
    @ViewBuilder private func listRow(_ entry: Entry) -> some View {
        entryRow(entry)
            .historyCardRow()
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button(role: .destructive) {
                    withAnimation(.smooth) {
                        if entry.isConversation { history.deleteSession(entry.id) } else { history.delete(entry.items[0]) }
                    }
                } label: { SwipeIcon("trash.fill", "Delete") }.tint(.red)
            }
            .swipeActions(edge: .leading) {
                if !entry.isConversation {
                    // read it aloud from the saved text (speed, translation, keeps going with the screen locked)
                    Button { listenItem = entry.items[0] } label: { SwipeIcon("play.fill", "Listen") }.tint(.green)
                    Button { copy(entry.items[0]) } label: { SwipeIcon("doc.on.doc.fill", "Copy") }.tint(.brand)
                }
            }
            .gesture(HoldGesture { holdToSelect(entry.id) })
    }

    /// One entry. Selecting: the card toggles its own selection (its type icon becomes a check circle in the
    /// same place, so no card changes size and nothing moves); otherwise it opens the entry.
    @ViewBuilder private func entryRow(_ entry: Entry) -> some View {
        let mark: Bool? = selecting ? selection.contains(entry.id) : nil
        let card = Group {
            if entry.isConversation { ConversationRow(items: entry.items, mark: mark) }
            else { HistoryRow(item: entry.items[0], mark: mark) }
        }
        .historyCard(chevron: !selecting)
        // one button in both modes (a link while browsing and a button while selecting were two different
        // views, so the switch couldn't animate): it opens the entry, or ticks it while selecting
        Button {
            if let h = heldAt, Date().timeIntervalSince(h) < 1.5 { heldAt = nil; return }
            if selecting {
                withAnimation(.snappy(duration: 0.25)) {
                    if selection.contains(entry.id) { selection.remove(entry.id) } else { selection.insert(entry.id) }
                }
            } else {
                path.append(entry.isConversation ? .conversation(entry.id) : .dictation(entry.items[0]))
            }
        } label: { card }
        .buttonStyle(CardPressStyle())
        .sensoryFeedback(.selection, trigger: selection.contains(entry.id))
    }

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
        return query.isEmpty ? out : out.filter { $0.matches(query) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                // the filter as chips at the top (one tap, always in view), not a menu behind a toolbar button
                if !history.items.isEmpty && !selecting {
                    FilterChips(filter: $filter)
                        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 6, trailing: 0))
                        .listRowBackground(Color.page)
                        .listRowSeparator(.hidden)
                }
                ForEach(days, id: \.day) { group in
                    Section {
                        ForEach(group.entries) { entry in
                            listRow(entry)
                        }
                    } header: {
                        // a clear day heading: white and bold over the black, not the default grey caps
                        Text(Self.dayTitle(group.day))
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Color(uiColor: .label))  // .primary came out grey: the header style dims it
                            .textCase(nil)
                    }
                    // the index down the right edge: tap or slide to jump through time (iOS 26)
                    .dayIndexLabel(Self.indexTitle(group.day))
                }
            }
            // Plain list, each card drawn by its row: a swipe slides the whole card (an inset-grouped list keeps the
            // card in place and slides only its contents, clipped at its edge)
            .listStyle(.plain)
            // black, high contrast: full-width rows on pure black, hairline separators, no light behind
            .scrollContentBackground(.hidden)
            .background(Color.page.ignoresSafeArea())
            .listSectionSpacing(4)  // days follow each other closely; the bold heading is the divider
            .onAppear { if cache == nil { rebuild() } }
            .onChange(of: history.items) { rebuild() }  // in the change's own transaction: deletes still animate
            .onChange(of: query) { rebuild() }
            .onChange(of: filter) { rebuild() }
            // the date index only while the list moves fast (a flick gliding on), like iOS's fast-scroll handle
            .dayIndexVisible(showIndex)
            .onScrollPhaseChange { _, phase in
                switch phase {
                case .decelerating, .animating:
                    hideIndex?.cancel()
                    if !showIndex { withAnimation(.easeOut(duration: 0.2)) { showIndex = true } }
                case .idle:
                    hideIndex?.cancel()
                    hideIndex = Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        guard !Task.isCancelled else { return }
                        withAnimation(.easeIn(duration: 0.3)) { showIndex = false }
                    }
                default:
                    hideIndex?.cancel()  // a finger on the list (or the index): keep it as it is
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .dictation(let item):
                    DictationDetail(item: item)
                case .conversation(let id):
                    ConversationDetail(session: id)
                }
            }
            .overlay {
                if history.items.isEmpty {
                    ContentUnavailableView {
                        Label("No Dictations Yet", systemImage: "waveform")
                    } description: {
                        Text("What you dictate shows up here. It never leaves this iPhone.")
                    }
                } else if entries.isEmpty && !query.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else if entries.isEmpty, let filter {
                    ContentUnavailableView {
                        Label(Self.emptyTitle(filter), systemImage: Self.icon(filter))
                    } description: {
                        Text(Self.emptyText(filter))
                    }
                }
            }
            .searchable(text: $query, prompt: "Search dictations")
            // while selecting, the title itself counts ("2 Selected"), like Mail and Photos: a subtitle line
            // under it pushed the whole list down
            .navigationTitle(selecting ? String(format: "%lld Selected".localized, selection.count) : "History".localized)
            #if DEBUG
            // HOVIR_HISTORY_SELECT=1: open in Select mode with two entries ticked (simulator screenshots)
            .task {
                guard ProcessInfo.processInfo.environment["HOVIR_HISTORY_SELECT"] != nil else { return }
                try? await Task.sleep(for: .seconds(1))
                withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) {
                    editMode = .active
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
                        Button(role: .destructive) { confirmDeleteSelected = true } label: {
                            Label("Delete", systemImage: "trash").padding(.horizontal, 10)
                        }
                        .disabled(selection.isEmpty)
                        .tint(.red)
                    }
                    if #available(iOS 26, *) { ToolbarSpacer(.flexible, placement: .bottomBar) }
                } else {
                    // transcribe a voice message or recording from Files
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Transcribe Audio File", systemImage: "waveform.badge.plus") { importing = true }
                            .tint(.primary)
                    }
                }
                if !selecting && !history.items.isEmpty {
                    if #available(iOS 26, *) { ToolbarSpacer(.fixed, placement: .topBarTrailing) }
                    // the filter lives in the chips at the top of the list; here only Select
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Select") { withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) { editMode = .active } }
                            .tint(.primary)
                    }
                }
            }
            .toolbar(selecting ? .hidden : .automatic, for: .tabBar)
            .sheet(item: $listenItem) { ListenView(saved: $0) }
            .fileImporter(isPresented: $importing, allowedContentTypes: FileTranscriber.types) { result in
                if case .success(let url) = result { FileTranscriber.shared.open(url) }
            }
            .confirmationDialog(String(format: "Delete %lld items?".localized, selection.count),
                                isPresented: $confirmDeleteSelected, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { deleteSelected() }
            } message: {
                Text("This can't be undone.")
            }
            .confirmationDialog("Delete all dictations?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Delete All", role: .destructive) { history.clear() }
            } message: {
                Text("This can't be undone.")
            }
            .sensoryFeedback(.success, trigger: copied)
        }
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
        withAnimation(.smooth) {
            for e in selectedEntries {
                if e.isConversation { history.deleteSession(e.id) } else { history.delete(e.items[0]) }
            }
        }
        endSelecting()
    }

    private func endSelecting() {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) {
            editMode = .inactive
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

    /// Short label for the right-edge index: "Today", "Yday", "28 Nov", "Mar 2025" for older years.
    static func indexTitle(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Today".localized }
        if cal.isDateInYesterday(day) { return "Yday".localized }
        if cal.isDate(day, equalTo: Date(), toGranularity: .year) {
            return day.formatted(.dateTime.day().month(.abbreviated))
        }
        return day.formatted(.dateTime.month(.abbreviated).year())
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
                MetaLine(date: item.date,
                         language: item.lang.isEmpty ? nil : Bridge.shortName(item.lang),
                         detail: item.url.flatMap(HistoryView.site)
                            ?? Duration.seconds(item.duration).formatted(.units(allowed: [.minutes, .seconds], width: .narrow)))
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityHint(HistoryView.name(item.kind))
    }
}

/// A row's quiet bottom line, identical in shape for every kind of entry: time · language · detail.
private struct MetaLine: View {
    let date: Date
    let language: String?
    let detail: String

    var body: some View {
        // the time is on the first line (EntryHeadline); here only language and length
        Text(((language.map { [$0] } ?? []) + [detail]).joined(separator: "  ·  "))
            .font(.footnote)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
}

private extension Color {
    /// History's page: pure black in dark mode, pure white in light mode (no grey grouped background)
    static let page = Color(uiColor: .systemBackground)
}

/// All · Voice · Keyboard · Translation · Articles, as a row of chips: the chosen one solid white, the others dim
/// glass-like capsules; each kind's symbol in its colour, the same as in the rows below.
private struct FilterChips: View {
    @Binding var filter: Dictation.Kind?

    var body: some View {
        // all of them in one row when they fit, else the row scrolls sideways (every chip keeps its name)
        ViewThatFits(in: .horizontal) {
            chips.padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) { chips.padding(.horizontal, 16) }
                .scrollClipDisabled()
        }
        .sensoryFeedback(.selection, trigger: filter)
    }

    private var chips: some View {
        HStack(spacing: 6) {
            chip("All", icon: nil, kind: nil)
            chip("Voice", icon: HistoryView.icon(.voiceNote), kind: .voiceNote)
            chip("Keyboard", icon: HistoryView.icon(.keyboard), kind: .keyboard)
            chip("Translation", icon: HistoryView.icon(.conversation), kind: .conversation)
            chip("Articles", icon: HistoryView.icon(.article), kind: .article)
        }
        .fixedSize()
    }

    private func chip(_ title: LocalizedStringKey, icon: String?, kind: Dictation.Kind?) -> some View {
        let on = filter == kind
        return Button {
            withAnimation(.snappy(duration: 0.25)) { filter = kind }
        } label: {
            HStack(spacing: 5) {
                if let icon, let kind {
                    Image(systemName: icon)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(on ? Color.page : HistoryView.color(kind))
                }
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(on ? Color.page : Color(uiColor: .label))
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(on ? Color(uiColor: .label) : Color.primary.opacity(0.08), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A row's first line(s): what was said, up to two lines (a short entry stays one line: no reserved gap),
/// with its time on the right, on the first line's baseline, like Mail and Messages.
private struct EntryHeadline: View {
    let text: String
    let date: Date
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(text)
                .font(.body)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(date.formatted(.dateTime.hour().minute()))
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}

/// The entry's kind at a glance: a small tinted circle with its symbol.
private struct KindBadge: View {
    let kind: Dictation.Kind
    /// selecting: a check circle in the badge's place (nil: the kind's symbol)
    var mark: Bool? = nil
    var body: some View {
        ZStack {
            // the kind's symbol alone, in the kind's colour (no disc)
            Image(systemName: HistoryView.icon(kind))
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(HistoryView.color(kind))
                .frame(width: 32, height: 32)
                .opacity(mark == nil ? 1 : 0)
                .scaleEffect(mark == nil ? 1 : 0.6)
            Image(systemName: mark == true ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(mark == true ? Color.brand : Color.secondary)
                .contentTransition(.symbolEffect(.replace.offUp))
                .opacity(mark == nil ? 0 : 1)
                .scaleEffect(mark == nil ? 0.6 : 1)
        }
        .frame(width: 32, height: 32)
        .offset(y: -6)  // the symbol centred on the first line's capitals
        .accessibilityHidden(true)
    }
}

/// One dictation, full text, selectable; actions in the toolbar.
struct DictationDetail: View {
    let item: Dictation
    @EnvironmentObject private var history: HistoryStore
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var confirmDelete = false
    @State private var rewriting = false
    @State private var listening = false

    private var words: Int { item.text.split(whereSeparator: \.isWhitespace).count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // everything about the entry, and what can be done with it, first; then the text itself
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                    meta(item.url == nil ? "Recorded" : "Saved", item.date.formatted(date: .abbreviated, time: .shortened))
                    if !item.lang.isEmpty { meta("Language", item.lang.uppercased()) }
                    if let url = item.url, let site = HistoryView.site(url) {
                        meta("Source", site)
                    } else {
                        meta("Length", Duration.seconds(item.duration).formatted(.units(allowed: [.minutes, .seconds], width: .wide)))
                    }
                    meta("Words", "\(words)")
                }
                .font(.subheadline)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background.secondary, in: .rect(cornerRadius: 20))

                HStack(spacing: 12) {
                    // read it aloud from the saved text (no network), with speed and translation
                    Button { listening = true } label: {
                        Label("Listen", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .glassButtonStyle(prominent: true)
                    .tint(Color.brand)
                    // a saved article: its page, in Safari
                    if let url = item.url {
                        Link(destination: url) {
                            Label("Original", systemImage: "safari").frame(maxWidth: .infinity)
                        }
                        .glassButtonStyle()
                    }
                }
                .controlSize(.large)
                .lineLimit(1)

                Text(item.text)
                    .font(.system(.title2, design: .rounded, weight: .medium))
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let t = item.translation {
                    TranslationCard(text: t)
                }
            }
            .padding(24)
        }
        .navigationTitle(HistoryView.dayTitle(Calendar.current.startOfDay(for: item.date)))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if Rewriter.isAvailable {
                    Button("Rewrite", systemImage: "wand.and.stars") { rewriting = true }
                }
                Button("Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                    UIPasteboard.general.string = item.text
                    copied.toggle()
                }
                ShareLink(item: item.text) { Image(systemName: "square.and.arrow.up") }
                Menu {
                    Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("More")
            }
        }
        // white toolbar (and back button), like the rest of the app; Delete in the menu stays red
        .tint(.primary)
        .confirmationDialog("Delete this dictation?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                history.delete(item)
                dismiss()
            }
        } message: {
            Text("This can't be undone.")
        }
        .sensoryFeedback(.success, trigger: copied)
        .sheet(isPresented: $rewriting) { RewriteView(original: item.text) }
        .sheet(isPresented: $listening) { ListenView(saved: item) }
    }

    private func meta(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label.localized).foregroundStyle(.secondary)
            Text(value)
        }
    }
}

/// A translation conversation in the list: its languages, its first phrases (a dot in each speaker's colour),
/// when it happened and how many phrases it has.
private struct ConversationRow: View {
    /// newest first, as stored
    let items: [Dictation]
    /// selecting: whether it is ticked (nil: not selecting)
    var mark: Bool? = nil

    private var phrases: [SavedPhrase] { items.reversed().flatMap { $0.phrases ?? [] } }
    private var langs: [String] {
        var seen: [String] = []
        for p in phrases { for l in [p.lang, p.target].compactMap({ $0 }) where !seen.contains(l) { seen.append(l) } }
        return seen.sorted { $0 == "uk" && $1 != "uk" }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            KindBadge(kind: .conversation, mark: mark)
            VStack(alignment: .leading, spacing: 4) {
                // how it started: the first phrase only, no translation
                EntryHeadline(text: phrases.first?.text ?? "", date: items.last?.date ?? Date())
                MetaLine(date: items.last?.date ?? Date(),
                         language: langs.isEmpty ? nil : langs.map(Bridge.shortName).joined(separator: " ⇄ "),
                         detail: String(localized: "\(phrases.count) phrases"))  // plural-aware (1 phrase, 4 фрази, 5 фраз)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

/// One conversation, as it looked on the Dictate screen: bubbles on each language's side. Swipe a bubble to
/// reveal its trash button; Copy, Share and Delete for the whole conversation at the bottom.
struct ConversationDetail: View {
    let session: UUID
    @EnvironmentObject private var history: HistoryStore
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var confirmDelete = false

    /// oldest first
    private var items: [Dictation] { history.items.filter { $0.session == session }.reversed() }
    private var phrases: [SavedPhrase] { items.flatMap { $0.phrases ?? [] } }
    /// the left-hand language: Ukrainian when it is in the conversation, else whoever spoke first
    private var leftLang: String? { phrases.contains { $0.lang == "uk" } ? "uk" : phrases.first?.lang }

    static func transcript(_ items: [Dictation]) -> String {
        items.flatMap { $0.phrases ?? [] }
            .map { [$0.text, $0.translation.map { "→ " + $0 }].compactMap { $0 }.joined(separator: "\n") }
            .joined(separator: "\n\n")
    }

    var body: some View {
        List {
            if let start = items.first?.date {
                Text(start.formatted(date: .omitted, time: .shortened))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .conversationRow()
            }
            ForEach(phrases) { p in
                PhraseBubble(phrase: p.phrase, trailingSide: p.lang != leftLang)
                    .conversationRow()
                    .phraseActions(p.phrase, remove: { withAnimation(.smooth) { history.removePhrase(p.id) } })
            }
        }
        .conversationList()
        .animation(.smooth(duration: 0.25), value: phrases.map(\.id))
        .navigationTitle(HistoryView.dayTitle(Calendar.current.startOfDay(for: items.first?.date ?? Date())))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: phrases.isEmpty) { if phrases.isEmpty { dismiss() } }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                    UIPasteboard.general.string = Self.transcript(items)
                    copied.toggle()
                }
                ShareLink(item: Self.transcript(items)) { Image(systemName: "square.and.arrow.up") }
                Menu {
                    Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("More")
            }
        }
        // white toolbar (and back button), like the rest of the app; Delete in the menu stays red
        .tint(.primary)
        .confirmationDialog("Delete this conversation?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                history.deleteSession(session)
                dismiss()
            }
        } message: {
            Text("This can't be undone.")
        }
        .sensoryFeedback(.success, trigger: copied)
    }
}

private extension View {
    /// An entry as a card: its own rounded background and chevron, so it moves as one when swiped.
    /// chevron: hidden (not removed, so nothing reflows) while selecting
    func historyCard(chevron: Bool = true) -> some View {
        // no chevron: a full-width row opens on tap, like Mail and Voice Memos; the time sits at the right edge
        self.frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 20)
        .padding(.trailing, 16)
        .padding(.vertical, 10)
        .contentShape(.rect)  // the whole width is tappable, not just the text
    }

    /// The row around a card: no background, separator or system chevron of its own; the page's margins.
    @ViewBuilder func historyCardRow() -> some View {
        let row = self
            .listRowInsets(EdgeInsets())  // edge to edge: the row draws its own padding and press highlight
            .listRowBackground(Color.page)
            .listRowSeparatorTint(Color.primary.opacity(0.14))
            .alignmentGuide(.listRowSeparatorLeading) { _ in 64 }  // under the text, not the badge
        if #available(iOS 26, *) { row.navigationLinkIndicatorVisibility(.hidden) } else { row }
    }

    /// iOS 26, while selecting: "3 Selected" under the title
    @ViewBuilder func navigationSubtitleCount(_ n: Int?) -> some View {
        if #available(iOS 26, *), let n { self.navigationSubtitle(String(format: "%lld Selected".localized, n)) } else { self }
    }

    /// iOS 26: a label for this section in the list's right-edge index
    @ViewBuilder func dayIndexLabel(_ text: String) -> some View {
        if #available(iOS 26, *) { self.sectionIndexLabel(Text(text)) } else { self }
    }

    /// iOS 26: show the right-edge section index (fast scrolling through days)
    @ViewBuilder func dayIndexVisible(_ shown: Bool) -> some View {
        if #available(iOS 26, *) { self.listSectionIndexVisibility(shown ? .visible : .hidden) } else { self }
    }
}

/// A swipe action as its icon alone, filled and larger; the title stays for VoiceOver.
/// A history row's tap: the row lights up while pressed (what a list row's highlight did) and fades back.
/// A button's press is cancelled the moment the list starts scrolling, so this never fights a swipe.
private struct CardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            // full-width rows: a highlight across the whole row while pressed, like Settings and Mail
            .background(Color.primary.opacity(configuration.isPressed ? 0.1 : 0))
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
