import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var history: HistoryStore
    @Namespace private var zoom
    @State private var query = ""
    @State private var confirmClear = false
    @State private var copied = false

    /// A plain dictation, or a whole translation conversation (its utterances newest first).
    private struct Entry: Identifiable {
        let id: UUID
        var items: [Dictation]
        let isConversation: Bool
        var date: Date { items[0].date }
        func matches(_ q: String) -> Bool {
            items.contains { $0.text.localizedCaseInsensitiveContains(q) || ($0.translation?.localizedCaseInsensitiveContains(q) ?? false) }
        }
    }

    private enum Route: Hashable { case dictation(Dictation), conversation(UUID) }

    /// Utterances of one conversation fold into one entry, placed where its newest utterance is.
    private var entries: [Entry] {
        var out: [Entry] = [], at: [UUID: Int] = [:]
        for d in history.items {
            if let s = d.session {
                if let i = at[s] { out[i].items.append(d) } else { at[s] = out.count; out.append(Entry(id: s, items: [d], isConversation: true)) }
            } else {
                out.append(Entry(id: d.id, items: [d], isConversation: false))
            }
        }
        return query.isEmpty ? out : out.filter { $0.matches(query) }
    }

    /// Newest day first, entries within a day newest first.
    private var days: [(day: Date, entries: [Entry])] {
        Dictionary(grouping: entries) { Calendar.current.startOfDay(for: $0.date) }
            .map { (day: $0.key, entries: $0.value.sorted { $0.date > $1.date }) }
            .sorted { $0.day > $1.day }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(days, id: \.day) { group in
                    Section(Self.dayTitle(group.day)) {
                        ForEach(group.entries) { entry in
                            if entry.isConversation {
                                NavigationLink(value: Route.conversation(entry.id)) { ConversationRow(items: entry.items) }
                                    .matchedTransitionSource(id: entry.id, in: zoom)
                                    .swipeActions(edge: .trailing) {
                                        Button("Delete", systemImage: "trash", role: .destructive) { history.deleteSession(entry.id) }
                                    }
                                    .contextMenu {
                                        Button("Copy", systemImage: "doc.on.doc") {
                                            UIPasteboard.general.string = ConversationDetail.transcript(entry.items.reversed())
                                            copied.toggle()
                                        }
                                        Button("Delete", systemImage: "trash", role: .destructive) { history.deleteSession(entry.id) }
                                    }
                            } else {
                                let item = entry.items[0]
                            NavigationLink(value: Route.dictation(item)) { HistoryRow(item: item) }
                                .matchedTransitionSource(id: item.id, in: zoom)
                                .swipeActions(edge: .trailing) {
                                    Button("Delete", systemImage: "trash", role: .destructive) { history.delete(item) }
                                }
                                .swipeActions(edge: .leading) {
                                    Button("Copy", systemImage: "doc.on.doc") { copy(item) }.tint(.brand)
                                }
                                .contextMenu {
                                    Button("Copy", systemImage: "doc.on.doc") { copy(item) }
                                    ShareLink(item: item.text)
                                    Button("Delete", systemImage: "trash", role: .destructive) { history.delete(item) }
                                } preview: {
                                    Text(item.text).padding().frame(width: 320, alignment: .leading)
                                }
                            }
                        }
                    }
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .dictation(let item):
                    DictationDetail(item: item)
                        .navigationTransition(.zoom(sourceID: item.id, in: zoom))
                case .conversation(let id):
                    ConversationDetail(session: id)
                        .navigationTransition(.zoom(sourceID: id, in: zoom))
                }
            }
            .overlay {
                if history.items.isEmpty {
                    ContentUnavailableView {
                        Label("No Dictations Yet", systemImage: "waveform")
                    } description: {
                        Text("What you dictate shows up here. It never leaves this iPhone.")
                    }
                } else if entries.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .searchable(text: $query, prompt: "Search dictations")
            .navigationTitle("History")
            .toolbar {
                if !history.items.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Clear All", systemImage: "trash", role: .destructive) { confirmClear = true }
                    }
                }
            }
            .confirmationDialog("Delete all dictations?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Delete All", role: .destructive) { history.clear() }
            } message: {
                Text("This can't be undone.")
            }
            .sensoryFeedback(.success, trigger: copied)
        }
    }

    private func copy(_ item: Dictation) {
        UIPasteboard.general.string = item.text
        copied.toggle()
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

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(item.text)
                .font(.body)
                .lineLimit(3)
            if let t = item.translation {
                Label(t, systemImage: "translate")
                    .font(.subheadline)
                    .foregroundStyle(Color.brand)
                    .lineLimit(2)
            }
            HStack(spacing: 6) {
                Text(item.date, format: .dateTime.hour().minute())
                if !item.lang.isEmpty {
                    Text("·")
                    Text(item.lang.uppercased()).fontWeight(.semibold)
                }
                Text("·")
                Text(Duration.seconds(item.duration), format: .units(allowed: [.minutes, .seconds], width: .narrow))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

/// One dictation, full text, selectable; actions in the toolbar.
struct DictationDetail: View {
    let item: Dictation
    @EnvironmentObject private var history: HistoryStore
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var confirmDelete = false

    private var words: Int { item.text.split(whereSeparator: \.isWhitespace).count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(item.text)
                    .font(.system(.title2, design: .rounded, weight: .medium))
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let t = item.translation {
                    TranslationCard(text: t)
                }

                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                    meta("Recorded", item.date.formatted(date: .abbreviated, time: .shortened))
                    if !item.lang.isEmpty { meta("Language", item.lang.uppercased()) }
                    meta("Length", Duration.seconds(item.duration).formatted(.units(allowed: [.minutes, .seconds], width: .wide)))
                    meta("Words", "\(words)")
                }
                .font(.subheadline)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background.secondary, in: .rect(cornerRadius: 20))
            }
            .padding(24)
        }
        .navigationTitle(HistoryView.dayTitle(Calendar.current.startOfDay(for: item.date)))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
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
        .confirmationDialog("Delete this dictation?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                history.delete(item)
                dismiss()
            }
        } message: {
            Text("This can't be undone.")
        }
        .sensoryFeedback(.success, trigger: copied)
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

    private var phrases: [SavedPhrase] { items.reversed().flatMap { $0.phrases ?? [] } }
    private var langs: [String] {
        var seen: [String] = []
        for p in phrases { for l in [p.lang, p.target].compactMap({ $0 }) where !seen.contains(l) { seen.append(l) } }
        return seen.sorted { $0 == "uk" && $1 != "uk" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "bubble.left.and.text.bubble.right.fill")
                    .foregroundStyle(Color.brand)
                Text("Conversation").font(.subheadline.weight(.semibold))
                Spacer(minLength: 4)
                ForEach(langs, id: \.self) { LanguageChip(code: $0) }
            }
            ForEach(phrases.prefix(3)) { p in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(Color.language(p.lang)).frame(width: 7, height: 7)
                    Text(p.text).lineLimit(1)
                }
                .font(.body)
            }
            HStack(spacing: 6) {
                Text(items.last?.date ?? Date(), format: .dateTime.hour().minute())
                if let first = items.last?.date, let last = items.first?.date,
                   Calendar.current.dateComponents([.minute], from: first, to: last).minute ?? 0 > 0 {
                    Text("–")
                    Text(last, format: .dateTime.hour().minute())
                }
                Text("·")
                Text("\(phrases.count) phrases")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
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
