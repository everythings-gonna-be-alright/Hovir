import SwiftUI

/// One History entry: its facts, its actions, then its text (selectable).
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
    @Environment(\.colorScheme) private var scheme
    /// the scroll view's height: the page fills at least that, so the text's card reaches the bottom
    @State private var visibleHeight: CGFloat = 0
    @ObservedObject private var nowPlaying = NowPlaying.shared
    @ObservedObject private var queue = ListeningQueue.shared

    private var words: Int { item.text.split(whereSeparator: \.isWhitespace).count }

    /// what it is: its kind (Voice Note, Keyboard, Article…), or with its recording kept a Voice Memo / Keyboard Recording
    private var kindName: String { Dictation.typeName(kind: item.kind, hasRecording: item.recording != nil) }

    /// Settings' look: what it is and when (the intro block, in its kind's colour), its facts in a card, the actions
    /// (Listen first, in Liquid Glass), then the text on glass; the rarer actions in the ⋯ menu.
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                overview
                actions
                VStack(alignment: .leading, spacing: 20) {
                    SavedText(text: item.text, headline: item.kind == .article)
                    if let t = item.translation {
                        TranslationCard(text: t)
                    }
                }
                .padding(16)
                // the text's card takes all the room left on the screen, even for one word
                .frame(maxHeight: .infinity, alignment: .top)
                .settingsSurface()
            }
            .padding(.horizontal, Space.l)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(minHeight: visibleHeight, alignment: .top)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { visibleHeight = $0 }
            .readableColumn()
        .settingsBackground(HistoryView.area(item.kind))
        // its name is in the intro block; the bar shows it once the block has scrolled away (as Settings' pages)
        .settingsTitle(kindName, inIntro: true)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { moreMenu }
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

    /// What it is and its facts, one card: on top, tinted in its kind's colour, the kind's icon, name, date and time
    /// (as Settings' intro blocks); under it, clear glass, a Settings row per fact (Language, Length or Source, Words).
    private var overview: some View {
        let tint = HistoryView.tint(item.kind)
        return VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: HistoryView.icon(item.kind))
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(tint.gradient, in: .circle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(kindName)
                        .font(.title2.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    Text(item.date.formatted(date: .long, time: .shortened))
                        .font(.subheadline)
                        .foregroundStyle(.primary.opacity(0.75))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            .background(tint.opacity(scheme == .dark ? 0.30 : 0.18))
            if !item.lang.isEmpty {
                fact("Language", Bridge.languageName(item.lang), symbol: "globe")
                SettingsDivider()
            }
            if let url = item.url, let site = HistoryView.site(url) {
                fact("Source", site, symbol: "safari.fill")
                SettingsDivider()
            } else if item.duration > 0 {
                fact("Length", Duration.seconds(item.duration.rounded()).formatted(.time(pattern: .minuteSecond)),
                     symbol: "timer")
                SettingsDivider()
            }
            fact("Words", "\(words)", symbol: "textformat.size")
        }
        .clipShape(.rect(cornerRadius: Radius.card + 4, style: .continuous))
        .settingsSurface()
    }

    private func fact(_ label: String, _ value: String, symbol: String) -> some View {
        SettingsRow(title: label, symbol: symbol, color: SettingsTint.grey, chevron: false) {
            Text(value).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    /// The actions, under the facts: Listen (or Play, for a recording) tinted, the others clear glass circles.
    private var actions: some View {
        GlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                Button { NowPlaying.shared.open(.saved(item)) } label: { playFace }
                    .accessibilityLabel(item.recording != nil ? "Play" : "Listen")
                circle(copied ? "checkmark" : "doc.on.doc", label: "Copy") {
                    UIPasteboard.general.string = item.text
                    copied.toggle()
                }
                share
                if Rewriter.isAvailable {
                    circle("wand.and.stars", label: "Rewrite") { rewriting = true }
                }
            }
        }
        .buttonStyle(.plain)
    }

    /// The main action, made to be tapped: the play symbol in a white disc at the pill's left, its name, and a
    /// recording's length; blue glass with a soft glow of its own colour under it.
    private var playFace: some View {
        HStack(spacing: 10) {
            Image(systemName: "play.fill")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Color.brand)
                .offset(x: 1)   // the triangle's weight sits left of its frame: centred by eye
                .frame(width: 36, height: 36)
                .background(.white, in: .circle)
            Text((item.recording != nil ? "Play" : "Listen").localized)
                .font(.headline)
            Spacer(minLength: 0)
            if item.recording != nil, item.duration > 0 {
                Text(Duration.seconds(item.duration.rounded()).formatted(.time(pattern: .minuteSecond)))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .opacity(0.85)
            }
        }
        .foregroundStyle(.white)
        .padding(.leading, 8)
        .padding(.trailing, 18)
        .frame(maxWidth: .infinity, minHeight: 52)
        .glass(in: Capsule(), tint: Color.brand, interactive: true)
        .shadow(color: Color.brand.opacity(0.45), radius: 14, y: 6)
        .contentShape(Capsule())   // the whole pill takes the tap, not only its label
    }

    /// Share: the text; with a recording kept, a choice of the text or the audio.
    @ViewBuilder private var share: some View {
        if let url = item.recording {
            Menu {
                ShareLink(item: item.text) { Label("Text", systemImage: "text.alignleft") }
                ShareLink(item: url) { Label("Audio", systemImage: "waveform") }
            } label: {
                circleFace("square.and.arrow.up")
            }
            .accessibilityLabel("Share")
        } else {
            ShareLink(item: item.text) { circleFace("square.and.arrow.up") }
                .accessibilityLabel("Share")
        }
    }

    private func circleFace(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .medium))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 52, height: 52)
            .glass(in: Circle(), interactive: true)
            .contentShape(Circle())
    }

    private func circle(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { circleFace(symbol) }
            .accessibilityLabel(label.localized)
    }

    /// The rarer actions: edit, queue it, the page it came from, delete (its recording is shared from Share).
    private var moreMenu: some View {
        Menu {
            Button("Edit", systemImage: "pencil") { editing = true }
            // something is already being read: this can wait its turn instead of interrupting it
            if nowPlaying.model != nil {
                let queued = queue.items.contains { $0.source == .saved(item) }
                Button(queued ? "In Queue" : "Add to Queue", systemImage: queued ? "checkmark" : "text.badge.plus") {
                    queue.enqueue(.saved(item))
                }
                .disabled(queued)
            }
            if let url = item.url {
                Link(destination: url) { Label("Original", systemImage: "safari") }
            }
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("More")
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
