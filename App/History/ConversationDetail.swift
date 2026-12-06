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

/// One conversation, in History's own style (the Dictate screen has the Liquid Glass bubbles): flat bubbles on
/// the page, each speaker on their side. Swipe a phrase for its trash button; Copy, Share and Delete for the
/// whole conversation in the toolbar.
struct ConversationDetail: View {
    let session: UUID
    @EnvironmentObject private var history: HistoryStore
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var confirmDelete = false

    /// oldest first
    private var items: [Dictation] { history.items.filter { $0.session == session }.reversed() }
    private var phrases: [SavedPhrase] { items.flatMap { $0.phrases ?? [] } }
    /// the left-hand speaker's language: Ukrainian when it is in the conversation, else whoever spoke first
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
                    .listRowBackground(Color.page)
                    .listRowSeparator(.hidden)
            }
            ForEach(phrases) { p in
                HistoryPhraseRow(phrase: p.phrase, trailingSide: p.lang != leftLang)
                    .listRowBackground(Color.page)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .phraseActions(p.phrase, remove: { withAnimation(.smooth) { history.removePhrase(p.id) } })
            }
        }
            .readableColumn()
        // as the History list: plain, on the page colour, hairline separators
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.page.ignoresSafeArea())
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

/// A phrase of a saved conversation, flat (History's style, no glass) but on its speaker's side, like a chat:
/// the left-hand language in a grey bubble on the left, the other speaker in a light blue one on the right.
/// Inside: the direction (UA → EN) and a speaker for the translation, what was said, and its translation.
private struct HistoryPhraseRow: View {
    let phrase: Phrase
    /// the other speaker: on the right
    let trailingSide: Bool
    @Environment(\.colorScheme) private var scheme

    private var translation: String? {
        guard let t = phrase.translation, !t.isEmpty, phrase.target != nil else { return nil }
        return t
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                DirectionTag(from: phrase.lang, to: translation != nil ? phrase.target : nil)
                Spacer(minLength: 8)
                if let t = translation, let to = phrase.target { SpeakButton(text: t, lang: to) }
            }
            Text(phrase.text)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            if let t = translation, let to = phrase.target {
                Text(t)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .environment(\.locale, Locale(identifier: to))
            }
        }
        .textSelection(.enabled)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        // on black the tints need more strength to tell the two sides apart
        .background(bubble.fill(trailingSide ? Color.brand.opacity(scheme == .dark ? 0.3 : 0.13)
                                             : Color.primary.opacity(scheme == .dark ? 0.1 : 0.06)))
        // the other side's width left free, so which side a phrase is on shows at a glance
        .padding(trailingSide ? .leading : .trailing, 44)
        .frame(maxWidth: .infinity, alignment: trailingSide ? .trailing : .leading)
    }

    private var bubble: UnevenRoundedRectangle {
        // the corner on the speaker's side is tighter, like a chat bubble
        let big: CGFloat = 18, small: CGFloat = 5
        return UnevenRoundedRectangle(topLeadingRadius: big, bottomLeadingRadius: trailingSide ? big : small,
                                      bottomTrailingRadius: trailingSide ? small : big, topTrailingRadius: big,
                                      style: .continuous)
    }
}
