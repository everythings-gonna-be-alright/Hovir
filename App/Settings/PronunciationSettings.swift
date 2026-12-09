import SwiftUI

/// Settings › Voice › Pronunciation: the user's own readings for words the Ukrainian voice says wrong
/// (Pronunciations). A word, how to say it, and its stressed vowel picked with a tap; Listen plays it in the voice.
/// Added at the top, listed under it (each with Listen and its bin, the bin asked first).
struct PronunciationView: View {
    @State private var list = Pronunciations.list
    @State private var pendingDelete: WordReplacement?
    @State private var word = ""
    @State private var sayAs = ""
    /// which letter of `sayAs` is stressed
    @State private var stress: Int?
    @FocusState private var focus: Field?
    private enum Field { case word, sayAs }

    #if DEBUG
    /// HOVIR_SETTINGS=pronunciation: a word typed in, its stress picked, and one reading in the list (screenshots)
    init() {
        guard ProcessInfo.processInfo.environment["HOVIR_SETTINGS"] == "pronunciation" else { return }
        _word = State(initialValue: "аутсорсерів")
        _sayAs = State(initialValue: "аутсорсерів")
        _stress = State(initialValue: 4)
        _list = State(initialValue: [WordReplacement(from: "Intellias", to: "Інте\u{301}ліас")])
    }
    #endif

    private var reading: String { Pronunciations.stressed(sayAs.trimmingCharacters(in: .whitespaces), at: stress) }
    private var canAdd: Bool {
        !word.trimmingCharacters(in: .whitespaces).isEmpty && !sayAs.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        // a listed reading opened to change: the page scrolls up to the fields
        ScrollViewReader { proxy in
        SettingsPage("Pronunciation", area: .violet,
                     intro: .init(symbol: "character.bubble.fill",
                                  text: "Your own readings for words the Ukrainian voice says wrong.")) {
            SettingsSection {
                TextField("Word", text: $word)
                    .id("editor")
                    .focused($focus, equals: .word)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    // the reading starts as the word itself, so its vowels are there to stress at once; once
                    // written differently, it's left alone
                    .onChange(of: word) { old, new in
                        let was = old.trimmingCharacters(in: .whitespaces)
                        if sayAs.isEmpty || sayAs == was { sayAs = new.trimmingCharacters(in: .whitespaces) }
                    }
                    .onSubmit {
                        if sayAs.isEmpty { sayAs = word.trimmingCharacters(in: .whitespaces) }
                        focus = .sayAs
                    }
                    .settingsRow()
                SettingsDivider(inset: 16)
                TextField("Say It As", text: $sayAs)
                    .focused($focus, equals: .sayAs)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onChange(of: sayAs) { _, new in
                        // the stress stays on its letter while it's still a vowel there
                        if let s = stress, !(Array(new).indices.contains(s) && Pronunciations.isVowel(Array(new)[s])) { stress = nil }
                    }
                    .settingsRow()
                if !sayAs.trimmingCharacters(in: .whitespaces).isEmpty {
                    SettingsDivider(inset: 16)
                    StressPicker(text: sayAs, stress: $stress).settingsRow()
                }
                SettingsDivider(inset: 16)
                HStack {
                    Button("Listen", systemImage: "play.fill") { listen(reading) }
                        .disabled(sayAs.trimmingCharacters(in: .whitespaces).isEmpty)
                    Spacer()
                    // a word already listed (opened to change, or typed again): its reading is replaced
                    Button(editing ? "Save" : "Add", systemImage: editing ? "checkmark" : "plus", action: add)
                        .disabled(!canAdd)
                }
                .buttonStyle(CapsuleButton())
                .settingsRow()
            } footer: {
                Text("Tap the stressed vowel. For example, \u{201C}аутсорсерів\u{201D} said as \u{201C}аутсо\u{301}рсерів\u{201D}.")
            }
            if !list.isEmpty {
                SettingsSection {
                    ForEach(list) { r in
                        if r.id != list.first?.id { SettingsDivider(inset: 16) }
                        HStack(spacing: 8) {
                            Text(r.from).foregroundStyle(.secondary)
                            Image(systemName: "arrow.right").font(.caption).foregroundStyle(.tertiary)
                            Text(r.to)
                            Spacer(minLength: Space.s)
                            Button("Listen", systemImage: "play.fill") { listen(r.to) }
                                .labelStyle(.iconOnly)
                                .foregroundStyle(Color.brand)
                                .buttonStyle(.borderless)
                            // back into the fields above, its stressed vowel picked: change it and Save
                            Button("Edit", systemImage: "pencil") {
                                edit(r)
                                withAnimation(.smooth) { proxy.scrollTo("editor", anchor: .top) }
                            }
                                .labelStyle(.iconOnly)
                                .foregroundStyle(Color.brand)
                                .buttonStyle(.borderless)
                                .padding(.leading, 4)
                            Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = r }
                                .labelStyle(.iconOnly)
                                .foregroundStyle(SettingsTint.red)
                                .buttonStyle(.borderless)
                                .padding(.leading, 4)
                        }
                        .settingsRow()
                    }
                }
            }
        }
        .confirmationDialog("Delete this pronunciation?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let r = pendingDelete { withAnimation { list.removeAll { $0.id == r.id } }; Pronunciations.list = list }
                pendingDelete = nil
            }
        } message: {
            Text("You can add it again at any time.")
        }
        }
    }

    /// the word in the fields is one already listed
    private var editing: Bool {
        let w = word.trimmingCharacters(in: .whitespaces)
        return !w.isEmpty && list.contains { $0.from.caseInsensitiveCompare(w) == .orderedSame }
    }

    private func edit(_ r: WordReplacement) {
        word = r.from
        sayAs = Pronunciations.plain(r.to)
        stress = Pronunciations.stressIndex(r.to)
        focus = nil
    }

    private func listen(_ text: String) {
        Speaker.shared.speak(text, lang: "uk")
    }

    private func add() {
        guard canAdd else { return }
        let r = WordReplacement(from: word.trimmingCharacters(in: .whitespaces), to: reading)
        // the same word again: the new reading replaces the old
        list.removeAll { $0.from.caseInsensitiveCompare(r.from) == .orderedSame }
        withAnimation { list.insert(r, at: 0) }
        Pronunciations.list = list
        word = ""; sayAs = ""; stress = nil
        focus = .word
    }
}

/// The reading's letters, its vowels tappable: the tapped one is stressed (tapped again: none).
private struct StressPicker: View {
    let text: String
    @Binding var stress: Int?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(Array(text.enumerated()), id: \.offset) { i, c in
                    if Pronunciations.isVowel(c) {
                        Button {
                            stress = stress == i ? nil : i
                        } label: {
                            Text(stress == i ? String(c) + "\u{301}" : String(c))
                                .font(.title3.weight(.semibold))
                                .frame(minWidth: 28, minHeight: 36)
                                .foregroundStyle(stress == i ? Color.white : Color.primary)
                                .background(stress == i ? Color.brand : Color.primary.opacity(0.08), in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(String(c))
                        .accessibilityAddTraits(stress == i ? .isSelected : [])
                        .accessibilityHint("Stress this vowel")
                    } else {
                        Text(String(c))
                            .font(.title3)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
    }
}

/// Listen / Add: a soft capsule that reads in light and dark alike (the system's bordered style tinted .primary went
/// black on black in dark mode, its text lost); greyed while it can't be used.
private struct CapsuleButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(enabled ? Color.primary : Color.secondary)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(Color.primary.opacity(configuration.isPressed ? 0.16 : 0.08), in: .capsule)
            .opacity(enabled ? 1 : 0.6)
            .contentShape(.capsule)
    }
}
