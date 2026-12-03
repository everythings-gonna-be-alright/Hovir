import SwiftUI

/// Hold Translate: which two languages (TranslationLanguages), with Done.
struct TranslationPairSheet: View {
    @Binding var speakTranslation: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                TranslationLanguages(speakTranslation: $speakTranslation, onTurnOff: { dismiss() })
            }
            .navigationTitle("Translation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // plain glass, ink text: no accent (blue is for the languages chosen)
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .tint(.primary)
                }
            }
        }
    }
}

/// Which two languages translation is between: the pair as it is now (yours ⇄ theirs) at the top; your language
/// (the downloaded ones: three, All Languages shows the rest), then theirs, ready to use; then the language groups
/// still to download, each with its size, downloaded in place. Speak Translation and Turn Off at the bottom (the
/// sheet; Settings › Translation has its own switch). In the sheet (hold Translate) and Settings › Translation ›
/// Languages.
struct TranslationLanguages: View {
    @EnvironmentObject private var service: DictationService
    @ObservedObject private var store = SpeechModelStore.shared
    /// nil: no Speak Translation / Turn Off zone (Settings has them)
    var speakTranslation: Binding<Bool>?
    var onTurnOff: () -> Void = {}
    @State private var mine: String = ""

    /// every language of a pair, in the order offered (Ukrainian, English, then the others)
    private static let everyone: [String] = Bridge.allTranslatePairs.flatMap { Bridge.pairLangs($0.id) }
        .reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    @State private var allMine = false

    /// the languages you can speak now: their speech model is here (Ukrainian, English, and the downloaded ones;
    /// the others come with More Languages below)
    private var ready: [String] {
        _ = store.status  // downloaded meanwhile: one more
        return Self.everyone.filter { SpeechModel.model(for: $0).isInstalled }
    }

    /// your language's choices: up to three (yours among them), or all of them
    private var shownMine: [String] {
        let all = ready
        guard !allMine, all.count > 3 else { return all }
        return ["uk", "en", ["uk", "en"].contains(mine) ? all[2] : mine]
    }

    private var current: [String] { Bridge.pairLangs(service.translatePair) }

    /// the languages paired with `lang`, each with its pair's id and the speech model still to download (nil: ready)
    private func partners(_ lang: String) -> [(lang: String, pair: String, needs: SpeechModel?)] {
        _ = store.status  // downloaded meanwhile: ready now
        return Bridge.allTranslatePairs.compactMap { p in
            let l = Bridge.pairLangs(p.id)
            guard l.contains(lang) else { return nil }
            let needs = l.map(SpeechModel.model(for:)).first { !$0.isInstalled }
            return (l[0] == lang ? l[1] : l[0], p.id, needs)
        }
    }

    /// theirs, the side of the pair in use that isn't yours (nil: translation off, or a pair without your language)
    private var theirs: String? {
        guard current.count == 2, current.contains(mine) else { return nil }
        return current[0] == mine ? current[1] : current[0]
    }

    var body: some View {
        let all = partners(mine)
        let theirReady = all.filter { $0.needs == nil }
        // one row per group to download (Español, Italiano, Português come together)
        let groups = SpeechModel.allCases.filter { m in all.contains { $0.needs == m } }

                VStack(spacing: 14) {
                    // the pair as it is now: on the sheet itself, the zones under it
                    preview.padding(.top, 12).padding(.bottom, 6)

                    zone("I Speak", symbol: "person.fill") {
                        grid { ForEach(shownMine, id: \.self) { l in chip(l, selected: mine == l) { mine = l } } }
                        // the other downloaded languages: Español, Italiano, Português, Deutsch…
                        if ready.count > 3 {
                            Button {
                                withAnimation(.smooth(duration: 0.3)) { allMine.toggle() }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(allMine ? "Fewer Languages" : "All Languages")
                                    Image(systemName: "chevron.down")
                                        .font(.caption.weight(.semibold))
                                        .rotationEffect(.degrees(allMine ? 180 : 0))
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.brand)
                                .frame(maxWidth: .infinity)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    zone("They Speak", symbol: "person.2.fill",
                         note: "Each person speaks their own language: Hovir hears who is speaking and translates for the other.") {
                        if theirReady.isEmpty {
                            Text("Download a language below first.").foregroundStyle(.secondary)
                        } else {
                            // the same chips as I Speak: blue on the one in use
                            grid {
                                ForEach(theirReady, id: \.pair) { p in
                                    chip(p.lang, selected: service.translatePair == p.pair, rounded: true) { service.translatePair = p.pair }
                                }
                            }
                        }
                    }

                    if !groups.isEmpty {
                        zone("More Languages", symbol: "arrow.down.circle.fill",
                             note: "Speech recognition for these languages, downloaded once. Then they work offline.") {
                            ForEach(Array(groups.enumerated()), id: \.element) { i, m in
                                if i > 0 { Divider() }
                                download(m, for: all.filter { $0.needs == m }.map(\.lang))
                            }
                        }
                    }

                    if let speakTranslation { zone(nil, symbol: nil) {
                        Toggle(isOn: speakTranslation) {
                            Label("Speak Translation", systemImage: "speaker.wave.2")
                        }
                        .tint(Color.brand)
                        if !service.translatePair.isEmpty {
                            Divider()
                            Button(role: .destructive) {
                                service.translatePair = ""
                                onTurnOff()
                            } label: {
                                Label("Turn Off Translation", systemImage: "xmark.circle")
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.red)
                        }
                    } }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .sensoryFeedback(.selection, trigger: service.translatePair)
                .onAppear {
                    store.refresh()
                    // your side of the pair in use, else the iPhone's language when it can be spoken here
                    if mine.isEmpty { mine = current.first ?? (ready.contains(Bridge.defaultLang) ? Bridge.defaultLang : "uk") }
                }
    }

    /// One zone of the sheet: a card with its title (and symbol) at the top, its controls, and a note under them.
    private func zone<C: View>(_ title: LocalizedStringKey?, symbol: String?, note: LocalizedStringKey? = nil,
                               @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Label {
                    Text(title)
                } icon: {
                    if let symbol { Image(systemName: symbol).foregroundStyle(Color.brand) }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            }
            content()
            if let note {
                Text(note).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        // a light card on the sheet's glass: each zone reads as its own part
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(.systemBackground).opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
    }

    /// three chips to a row
    private func grid<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8, content: content)
    }

    /// A language as a chip (I Speak, They Speak): blue when it's the one chosen. Theirs in the rounded font,
    /// so the two rows read apart at a glance.
    private func chip(_ l: String, selected: Bool, rounded: Bool = false, pick: @escaping () -> Void) -> some View {
        Button { withAnimation(.smooth(duration: 0.25)) { pick() } } label: {
            Text(verbatim: Bridge.languageName(l))
                .font(.system(.subheadline, design: rounded ? .rounded : .default, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .foregroundStyle(selected ? Color.white : .primary)
                // Liquid Glass: clear, the one chosen tinted blue; it answers the touch
                .glass(in: .capsule, tint: selected ? Color.brand : nil, interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// The pair as it is now: your language ⇄ theirs, or an empty place for theirs while none is picked.
    private var preview: some View {
        HStack(spacing: 14) {
            badge(mine, filled: true)
            Image(systemName: "arrow.left.arrow.right")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)
            if let theirs {
                badge(theirs, filled: false)
            } else {
                VStack(spacing: 8) {
                    Circle()
                        .strokeBorder(Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                        .frame(width: 64, height: 64)
                        .overlay(Image(systemName: "questionmark").font(.title3.weight(.semibold)).foregroundStyle(.secondary))
                    Text("Choose below").font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.smooth(duration: 0.25), value: theirs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(theirs.map { "\(Bridge.languageName(mine)) ⇄ \(Bridge.languageName($0))" }
                            ?? Bridge.languageName(mine))
    }

    /// A language as a big monogram ("UA", "PT") with its name under it: yours filled blue, theirs outlined.
    private func badge(_ lang: String, filled: Bool) -> some View {
        VStack(spacing: 8) {
            Text(verbatim: Bridge.shortName(lang))
                .font(.title3.weight(.bold))
                .foregroundStyle(filled ? Color.white : Color.brand)
                .frame(width: 64, height: 64)
                .glass(in: .circle, tint: filled ? Color.brand : nil)
            Text(verbatim: Bridge.languageName(lang))
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .transition(.scale(scale: 0.8).combined(with: .opacity))
        .id(lang)
    }

    /// A language group to download: its languages (those that pair with yours), its size and Get, its progress,
    /// or Try Again after a failure.
    private func download(_ m: SpeechModel, for langs: [String]) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: langs.map(Bridge.languageName).joined(separator: ", "))
                    .foregroundStyle(.primary)
                switch store.status(of: m) {
                case .downloading(let p):
                    ProgressView(value: p).tint(Color.brand).padding(.top, 4)
                case .failed:
                    Text("Download failed").font(.footnote).foregroundStyle(.secondary)
                default:
                    Text(verbatim: String(format: "%lld MB".localized, m.downloadMB))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer()
            switch store.status(of: m) {
            case .downloading:
                EmptyView()
            case .failed:
                Button("Try Again") { store.download(m) }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderless)
            default:
                Button("Get") { store.download(m) }
                    .font(.subheadline.weight(.semibold))
                    .glassButtonStyle(prominent: true)
                    .tint(Color.brand)
            }
        }
    }
}
