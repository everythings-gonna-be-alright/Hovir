import SwiftUI

/// A translation conversation in the list: its languages, its first phrases (a dot in each speaker's colour),
/// when it happened and how many phrases it has.
struct ConversationRow: View {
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
