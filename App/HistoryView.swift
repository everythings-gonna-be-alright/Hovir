import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var history: HistoryStore
    @Namespace private var zoom
    @State private var query = ""
    @State private var confirmClear = false
    @State private var copied = false

    private var filtered: [Dictation] {
        query.isEmpty ? history.items : history.items.filter { $0.text.localizedCaseInsensitiveContains(query) }
    }

    /// Newest day first, items within a day newest first.
    private var days: [(day: Date, items: [Dictation])] {
        Dictionary(grouping: filtered) { Calendar.current.startOfDay(for: $0.date) }
            .map { (day: $0.key, items: $0.value) }
            .sorted { $0.day > $1.day }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(days, id: \.day) { group in
                    Section(Self.dayTitle(group.day)) {
                        ForEach(group.items) { item in
                            NavigationLink(value: item) { HistoryRow(item: item) }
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
            .navigationDestination(for: Dictation.self) { item in
                DictationDetail(item: item)
                    .navigationTransition(.zoom(sourceID: item.id, in: zoom))
            }
            .overlay {
                if history.items.isEmpty {
                    ContentUnavailableView {
                        Label("No Dictations Yet", systemImage: "waveform")
                    } description: {
                        Text("What you dictate shows up here. It never leaves this iPhone.")
                    }
                } else if filtered.isEmpty {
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
        if cal.isDateInToday(day) { return "Today" }
        if cal.isDateInYesterday(day) { return "Yesterday" }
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
            ToolbarItemGroup(placement: .bottomBar) {
                Button("Copy", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = item.text
                    copied.toggle()
                }
                Spacer()
                ShareLink(item: item.text)
                Spacer()
                Button("Delete", systemImage: "trash", role: .destructive) {
                    history.delete(item)
                    dismiss()
                }
            }
        }
        .sensoryFeedback(.success, trigger: copied)
    }

    private func meta(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value)
        }
    }
}
