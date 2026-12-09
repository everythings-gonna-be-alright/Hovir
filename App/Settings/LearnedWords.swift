import SwiftUI

/// Settings › Keyboard › Learned Words: what the keyboard suggests from the user's own typing (NextWordMemory, in
/// the App Group), each as the word before it → the word, with how often it was typed there. One can be removed
/// (a typo it picked up); Forget All at the bottom. The keyboard reads the file again each time it appears.
struct LearnedWordsView: View {
    @State private var learned: [NextWordMemory.Learned] = []
    @State private var search = ""
    @State private var showAll = false
    @State private var confirmForget = false

    private static let shown = 20

    private var matching: [NextWordMemory.Learned] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return learned }
        return learned.filter { $0.word.localizedCaseInsensitiveContains(q) || (!$0.startsSentence && $0.context.localizedCaseInsensitiveContains(q)) }
    }

    var body: some View {
        let rows = matching
        let visible = showAll || !search.isEmpty ? rows : Array(rows.prefix(Self.shown))
        SettingsPage("Learned Words", area: .amber,
                     intro: .init(symbol: "text.word.spacing",
                                  text: "Words the keyboard suggests from your typing, kept only on this iPhone.")) {
            if learned.isEmpty {
                SettingsCard {
                    Text("Type a word after the same word twice, and the keyboard starts suggesting it.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .settingsRow()
                }
            } else {
                SettingsCard {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Search", text: $search)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    .settingsRow()
                }
                SettingsSection {
                    ForEach(visible) { item in
                        if item.id != visible.first?.id { SettingsDivider(inset: 16) }
                        row(item)
                    }
                    if search.isEmpty && rows.count > Self.shown {
                        SettingsDivider(inset: 16)
                        SettingsShowMore(showAll: $showAll)
                    }
                } footer: {
                    Text("After a word, how many times you typed it.")
                }
                SettingsCard {
                    SettingsAction("Forget All", symbol: "eraser.fill", destructive: true) { confirmForget = true }
                }
                .confirmationDialog("Forget learned words?", isPresented: $confirmForget, titleVisibility: .visible) {
                    Button("Forget", role: .destructive) {
                        NextWordMemory(url: Bridge.nextWordMemoryURL).clear()
                        withAnimation { learned = [] }
                    }
                } message: {
                    Text("The keyboard forgets the words it learned from your typing. Its built-in suggestions stay.")
                }
            }
        }
        .onAppear { learned = NextWordMemory(url: Bridge.nextWordMemoryURL).learned() }
    }

    private func row(_ item: NextWordMemory.Learned) -> some View {
        HStack(spacing: 8) {
            Text(item.startsSentence ? "Sentence start".localized : item.context)
                .foregroundStyle(.secondary)
                .italic(item.startsSentence)
            Image(systemName: "arrow.right").font(.caption).foregroundStyle(.tertiary)
            Text(item.word)
            Spacer(minLength: Space.s)
            Text("\(item.count)×").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            Button("Remove", systemImage: "trash", role: .destructive) {
                NextWordMemory(url: Bridge.nextWordMemoryURL).forget(item.word, after: item.context)
                withAnimation { learned.removeAll { $0.id == item.id } }
            }
            .labelStyle(.iconOnly)
            .foregroundStyle(SettingsTint.red)
            .buttonStyle(.borderless)
            .padding(.leading, 4)
        }
        .lineLimit(1)
        .settingsRow()
    }
}
