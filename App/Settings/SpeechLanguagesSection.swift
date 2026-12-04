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
        // each group its own island: its row, and its Delete under it, apart from the other group's
        let groups = SpeechModel.allCases.filter { !$0.bundled }
        ForEach(groups, id: \.self) { m in
            Section {
                row(m)
            } header: {
                if showsHeader && m == groups.first { Text("More Languages") }
            } footer: {
                if m == groups.last { Text("Each group is downloaded once and then works offline, in the app and the keyboard.") }
            }
            // the groups close together: one list in islands, not separate topics
            .listSectionSpacing(m == groups.last ? .default : .compact)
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
            HStack {
                Text(verbatim: Self.title(m)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    .accessibilityLabel("Downloaded")
            }
            .accessibilityElement(children: .combine)
            // as the voices (Settings › Voice): a red Delete row under it, asked first (the question names it)
            Button("Delete", role: .destructive) { confirmDelete = m }
                // on the button itself: the question points at the Delete that was tapped
                .confirmationDialog(String(format: "Delete %@?".localized, Self.title(m)),
                                    isPresented: Binding(get: { confirmDelete == m }, set: { if !$0 { confirmDelete = nil } }),
                                    titleVisibility: .visible) {
                    Button("Delete", role: .destructive) { store.delete(m) }
                } message: {
                    Text("You can download it again at any time.")
                }
        case .downloading(let p):
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: Self.title(m))
                ProgressView(value: p).tint(Color.primary)
                Text(String(format: "%lld%% of %lld MB · keep Hovir open".localized, Int(p * 100), m.downloadMB))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        case .notInstalled, .failed:
            LabeledContent {
                Button(String(format: "Get · %lld MB".localized, m.downloadMB)) { store.download(m) }
                    .buttonStyle(.borderless)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: Self.title(m))
                    if case .failed(let why) = store.status(of: m) {
                        Text(why).font(.caption).foregroundStyle(Color.live)
                    }
                }
            }
        }
    }
}
