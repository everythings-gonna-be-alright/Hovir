import SwiftUI

/// One dictation, full text, selectable; actions in the toolbar.
struct DictationDetail: View {
    private let entry: Dictation
    @EnvironmentObject private var history: HistoryStore
    /// the entry as saved now (edited here, it changes under this screen)
    private var item: Dictation { history.items.first { $0.id == entry.id } ?? entry }
    @State private var editing = false

    init(item: Dictation) { entry = item }
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var confirmDelete = false
    @State private var rewriting = false
    @ObservedObject private var nowPlaying = NowPlaying.shared
    @ObservedObject private var queue = ListeningQueue.shared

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
                    Button { NowPlaying.shared.open(.saved(item)) } label: {
                        Label("Listen", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .glassButtonStyle(prominent: true)
                    .tint(Color.brand)
                    // something is already being read: this can wait its turn instead of interrupting it
                    if nowPlaying.model != nil {
                        let queued = queue.items.contains { $0.source == .saved(item) }
                        Button { queue.enqueue(.saved(item)) } label: {
                            Label(queued ? "In Queue" : "Add to Queue", systemImage: queued ? "checkmark" : "text.badge.plus")
                                .frame(maxWidth: .infinity)
                        }
                        .glassButtonStyle()
                        .disabled(queued)
                        .sensoryFeedback(.success, trigger: queued)
                    }
                    // a saved article: its page, in Safari (only its icon when three buttons share the row)
                    if let url = item.url {
                        Link(destination: url) {
                            if nowPlaying.model != nil {
                                Image(systemName: "safari").padding(.horizontal, 4)
                            } else {
                                Label("Original", systemImage: "safari").frame(maxWidth: .infinity)
                            }
                        }
                        .glassButtonStyle()
                        .accessibilityLabel("Original")
                    }
                }
                .controlSize(.large)
                .lineLimit(1)

                SavedText(text: item.text, headline: item.kind == .article)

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
                    Button("Edit", systemImage: "pencil") { editing = true }
                    Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("More")
            }
        }
        .sheet(isPresented: $editing) {
            TextEditSheet(text: item.text) { history.update(item, text: $0) }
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
    }

    private func meta(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label.localized).foregroundStyle(.secondary)
            Text(value)
        }
    }
}

/// Editing a saved text by hand: the whole text in an editor, saved on Save (Cancel keeps it as it was).
private struct TextEditSheet: View {
    @State var text: String
    let save: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    private let original: String

    init(text: String, save: @escaping (String) -> Void) {
        _text = State(initialValue: text)
        original = text
        self.save = save
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .font(.body)
                .lineSpacing(5)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 16)
                .focused($focused)
                .navigationTitle("Edit")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { save(trimmed); dismiss() }
                            .fontWeight(.semibold)
                            .disabled(trimmed.isEmpty || text == original)
                    }
                }
                .onAppear { focused = true }
        }
        .tint(.primary)
        .interactiveDismissDisabled(text != original)
    }
}

/// A saved text set for reading, like Notes or Books: body type with air between lines and between paragraphs;
/// a saved article's first block is its headline. Selectable.
private struct SavedText: View {
    let text: String
    /// the first block is the article's title (Listen saves it so)
    var headline = false

    private var blocks: [String] {
        text.components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { i, block in
                if headline && i == 0 && blocks.count > 1 {
                    Text(block)
                        .font(.title2.weight(.bold))
                        .padding(.bottom, 2)
                } else {
                    Text(block)
                        .font(.body)
                        .lineSpacing(5)
                }
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
