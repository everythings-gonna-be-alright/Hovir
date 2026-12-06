import SwiftUI

/// A group of History's entries the user made ("Work", "Ideas"): a name, a colour, and its entries (a dictation's
/// id, or a conversation's session id), oldest added first. An entry can be in any number of groups.
struct HistoryGroup: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var color: Tint
    var members: [UUID] = []

    /// Settings' bright colours, by name (kept in the file as their names)
    enum Tint: String, Codable, CaseIterable {
        case blue, teal, green, amber, red, pink, violet, indigo, grey
        var color: Color {
            switch self {
            case .blue: SettingsTint.blue
            case .teal: SettingsTint.teal
            case .green: SettingsTint.green
            case .amber: SettingsTint.amber
            case .red: SettingsTint.red
            case .pink: SettingsTint.pink
            case .violet: SettingsTint.violet
            case .indigo: SettingsTint.indigo
            case .grey: SettingsTint.grey
            }
        }
    }

    static let symbol = "folder.fill"
}

/// History's groups, as JSON beside history.json in Documents (their own file: history.json stays a plain list of
/// entries). Deleting a group never deletes its entries; entries deleted from History are let go of (`prune`).
final class HistoryGroups: ObservableObject {
    static let shared = HistoryGroups()

    @Published private(set) var groups: [HistoryGroup] = []
    private var url: URL?

    init(url: URL? = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("history-groups.json")) {
        self.url = url
        if let url, let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([HistoryGroup].self, from: data) {
            groups = saved
        }
    }

    func group(_ id: UUID) -> HistoryGroup? { groups.first { $0.id == id } }

    /// the groups an entry is in, in the groups' order
    func groups(of entry: UUID) -> [HistoryGroup] { groups.filter { $0.members.contains(entry) } }

    func contains(_ entry: UUID, in group: UUID) -> Bool { self.group(group)?.members.contains(entry) ?? false }

    /// A new group (last in the list); nil when the name is empty.
    @discardableResult
    func create(name: String, color: HistoryGroup.Tint) -> HistoryGroup? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let g = HistoryGroup(name: name, color: color)
        groups.append(g)
        save()
        return g
    }

    /// Renamed and recoloured (an empty name keeps the old one); its entries stay.
    func update(_ id: UUID, name: String, color: HistoryGroup.Tint) {
        guard let i = groups.firstIndex(where: { $0.id == id }) else { return }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { groups[i].name = name }
        groups[i].color = color
        save()
    }

    /// The group goes; its entries stay in History.
    func delete(_ id: UUID) {
        groups.removeAll { $0.id == id }
        save()
    }

    /// Puts a group where another one is (dragged onto its chip): moving forward it lands after it, back before it.
    func move(_ id: UUID, to target: UUID) {
        guard id != target, let from = groups.firstIndex(where: { $0.id == id }),
              let to = groups.firstIndex(where: { $0.id == target }) else { return }
        let g = groups.remove(at: from)
        groups.insert(g, at: to)
        save()
    }

    func add(_ entries: [UUID], to id: UUID) {
        guard let i = groups.firstIndex(where: { $0.id == id }) else { return }
        let new = entries.filter { !groups[i].members.contains($0) }
        guard !new.isEmpty else { return }
        groups[i].members += new
        save()
    }

    func remove(_ entries: Set<UUID>, from id: UUID) {
        guard let i = groups.firstIndex(where: { $0.id == id }) else { return }
        groups[i].members.removeAll { entries.contains($0) }
        save()
    }

    func toggle(_ entry: UUID, in id: UUID) {
        if contains(entry, in: id) { remove([entry], from: id) } else { add([entry], to: id) }
    }

    /// Lets go of entries no longer in History (deleted for good; the groups themselves stay).
    func prune(keeping ids: Set<UUID>) {
        var changed = false
        for i in groups.indices {
            let before = groups[i].members.count
            groups[i].members.removeAll { !ids.contains($0) }
            changed = changed || groups[i].members.count != before
        }
        if changed { save() }
    }

    #if DEBUG
    /// HOVIR_HISTORY_GROUPS=1: two sample groups holding History's first entries (screenshots; never saved)
    func demo(entries: [UUID]) {
        url = nil
        groups = [HistoryGroup(name: "Work".localized, color: .blue, members: Array(entries.prefix(3))),
                  HistoryGroup(name: "Ideas".localized, color: .amber, members: Array(entries.dropFirst(3).prefix(2)))]
    }
    #endif

    private func save() {
        guard let url, let data = try? JSONEncoder().encode(groups) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtection])
    }
}

/// A new group, or one being edited: its name and its colour, in Settings' look (a card of rows). New from a
/// selection or an entry: what it was made from goes into it (the caller's `save`).
struct GroupSheet: View {
    let editing: HistoryGroup?
    let save: (String, HistoryGroup.Tint) -> Void
    @State private var name: String
    @State private var color: HistoryGroup.Tint
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    init(editing: HistoryGroup? = nil, save: @escaping (String, HistoryGroup.Tint) -> Void) {
        self.editing = editing
        self.save = save
        _name = State(initialValue: editing?.name ?? "")
        // a new group: the next colour along, so groups don't all start blue
        let next = HistoryGroup.Tint.allCases[HistoryGroups.shared.groups.count % HistoryGroup.Tint.allCases.count]
        _color = State(initialValue: editing?.color ?? next)
    }

    private var empty: Bool { name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            VStack(spacing: Space.l) {
                SettingsCard {
                    HStack(spacing: 14) {
                        SettingsGlyph(symbol: HistoryGroup.symbol, color: color.color)
                            .animation(.snappy, value: color)
                        TextField("Name", text: $name)
                            .font(.body.weight(.semibold))
                            .focused($focused)
                            .submitLabel(.done)
                            .onSubmit { done() }
                    }
                    .settingsRow()
                    SettingsDivider()
                    // the colours as Settings' circles; the chosen one ringed
                    HStack(spacing: 0) {
                        ForEach(HistoryGroup.Tint.allCases, id: \.self) { t in
                            Button { color = t } label: {
                                Circle().fill(t.color.gradient)
                                    .frame(width: 26, height: 26)
                                    .padding(3)
                                    .overlay { if t == color { Circle().strokeBorder(Color.primary, lineWidth: 2) } }
                                    .frame(maxWidth: .infinity)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(t.rawValue)
                            .accessibilityAddTraits(t == color ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 12)
                }
                Spacer(minLength: 0)
            }
            .padding(Space.l)
            .navigationTitle(editing == nil ? "New Group" : "Edit Group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editing == nil ? "Create" : "Save") { done() }
                        .fontWeight(.semibold)
                        .disabled(empty)
                }
            }
            .sensoryFeedback(.selection, trigger: color)
        }
        .tint(.primary)
        .presentationDetents([.height(250)])
        .onAppear { focused = true }
    }

    private func done() {
        guard !empty else { return }
        save(name, color)
        dismiss()
    }
}

/// The ⋯ menu's groups for one entry: each group ticked when the entry is in it (a tap puts it in or takes it
/// out), then New Group… (made with this entry in it).
struct GroupsSubmenu: View {
    let entry: UUID
    let newGroup: () -> Void
    @ObservedObject private var groups = HistoryGroups.shared

    var body: some View {
        Menu {
            ForEach(groups.groups) { g in
                Toggle(isOn: Binding(get: { groups.contains(entry, in: g.id) },
                                     set: { _ in groups.toggle(entry, in: g.id) })) {
                    Label(g.name, systemImage: "folder")
                }
            }
            if !groups.groups.isEmpty { Divider() }
            Button("New Group…", systemImage: "folder.badge.plus", action: newGroup)
        } label: {
            Label("Add to Group", systemImage: "folder.badge.plus")
        }
    }
}

/// The groups an entry is in, as small dots of their colours after its row's line (up to three).
struct GroupDots: View {
    let entry: UUID
    @ObservedObject private var groups = HistoryGroups.shared

    var body: some View {
        let mine = groups.groups(of: entry)
        if !mine.isEmpty {
            HStack(spacing: 3) {
                ForEach(mine.prefix(3)) { g in Circle().fill(g.color.color).frame(width: 7, height: 7) }
            }
            .accessibilityElement()
            .accessibilityLabel(mine.map(\.name).joined(separator: ", "))
        }
    }
}
