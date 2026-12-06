import SwiftUI

/// Settings › Dictation › More Languages: the language groups beyond Ukrainian and English, each a speech model
/// to download (SpeechModelStore): Spanish / Italian / Portuguese (with English), French / German. Once one is
/// here its languages appear in every language picker, the keyboard's too.
struct SpeechLanguagesSection: View {
    @ObservedObject private var store = SpeechModelStore.shared
    @State private var confirmDelete: SpeechModel?
    /// "More Languages" over the first group (in Settings › Dictation; not on a page already titled so)
    var showsHeader = false

    var body: some View {
        // each group its own card (its row, and its Delete under it), close together under one heading
        let groups = SpeechModel.allCases.filter { !$0.bundled }
        VStack(spacing: Space.s) {
            if showsHeader { SettingsHeading("More Languages") }
            ForEach(groups, id: \.self) { m in
                SettingsCard { row(m) }
            }
            Text("Each group is downloaded once and then works offline, in the app and the keyboard.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.l)
        }
        .onAppear { store.refresh() }
    }

    /// "Español · Italiano · Português" (English comes with the app)
    static func title(_ m: SpeechModel) -> String {
        m.languages.filter { $0 != "en" }.map(Bridge.languageName).joined(separator: " · ")
    }

    @ViewBuilder private func row(_ m: SpeechModel) -> some View {
        switch store.status(of: m) {
        case .installed:
            // one line, the same in every island: the languages, a green ✓ at the right
            HStack(spacing: 14) {
                SettingsGlyph(symbol: "globe", color: SettingsTint.green)
                Text(verbatim: Self.title(m)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                Image(systemName: "checkmark.circle.fill").foregroundStyle(SettingsTint.green)
                    .accessibilityLabel("Downloaded")
            }
            .settingsRow()
            .accessibilityElement(children: .combine)
            SettingsDivider()
            // as the voices (Settings › Voice): a red Delete row under it, asked first (the question names it)
            SettingsAction("Delete", destructive: true) { confirmDelete = m }
                // on the button itself: the question points at the Delete that was tapped
                .confirmationDialog(String(format: "Delete %@?".localized, Self.title(m)),
                                    isPresented: Binding(get: { confirmDelete == m }, set: { if !$0 { confirmDelete = nil } }),
                                    titleVisibility: .visible) {
                    Button("Delete", role: .destructive) { store.delete(m) }
                } message: {
                    Text("You can download it again at any time.")
                }
        case .downloading(let p):
            SettingsProgressRow(title: Self.title(m), progress: p,
                                note: String(format: "%lld%% of %lld MB · keep Hovir open".localized, Int(p * 100), m.downloadMB))
        case .notInstalled, .failed:
            Button { store.download(m) } label: {
                HStack(spacing: 14) {
                    SettingsGlyph(symbol: "globe", color: SettingsTint.blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: Self.title(m)).foregroundStyle(.primary)
                        if case .failed(let why) = store.status(of: m) {
                            Text(why).font(.caption).foregroundStyle(Color.live)
                        }
                    }
                    Spacer(minLength: 8)
                    Text(String(format: "Get · %lld MB".localized, m.downloadMB))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.brand)
                }
                .settingsRow()
            }
            .buttonStyle(SettingsRowPress())
        }
    }
}
