import SwiftUI
import Translation

/// Settings › Translation › Language Packs: one row per pair this iPhone can translate (the one in use first):
/// works offline (both directions' Apple packs here), or what's missing with Download, which opens Apple's
/// download sheet for each missing direction in turn. Removing them is iOS Settings' job.
struct LanguagePacksSection: View {
    var body: some View {
        if #available(iOS 26, *) {
            LanguagePacksList()
        }
    }
}

@available(iOS 26, *)
private struct LanguagePacksList: View {
    enum PackState: Equatable { case checking, installed, missing, unsupported }

    @EnvironmentObject private var service: DictationService
    @State private var states: [String: PackState] = [:]
    @State private var download: TranslationSession.Configuration?
    /// the pair whose missing directions are being downloaded, one after the other
    @State private var downloading: String?
    @State private var showAll = false
    @Environment(\.scenePhase) private var scenePhase

    /// the pairs this iPhone can translate, the one in use first
    private var pairs: [String] {
        let all = Bridge.translatePairs.map(\.id)
        return all.filter { $0 == service.translatePair } + all.filter { $0 != service.translatePair }
    }

    /// a pair's two directions (each its own pack): ("uk", "en") and ("en", "uk")
    private static func directions(_ pair: String) -> [(String, String)] {
        let l = Bridge.pairLangs(pair)
        return l.count == 2 ? [(l[0], l[1]), (l[1], l[0])] : []
    }

    var body: some View {
        Section {
            // three (the one in use first), the rest behind Show More
            ForEach(showAll ? pairs : Array(pairs.prefix(3)), id: \.self) { row($0) }
            if pairs.count > 3 {
                Button {
                    withAnimation(.smooth(duration: 0.3)) { showAll.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text(showAll ? "Show Less" : "Show More")
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .rotationEffect(.degrees(showAll ? 180 : 0))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.brand)
                }
            }
        } header: {
            Text("Language Packs")
        } footer: {
            Text("✓ works offline. Remove packs in iOS Settings › Apps › Translate.")
        }
        .task { await refresh() }
        // back from iOS Settings (a pack removed there): look again
        .onChange(of: scenePhase) { if scenePhase == .active { Task { await refresh() } } }
        .translationTask(download) { session in
            let ok = (try? await session.prepareTranslation()) != nil
            download = nil
            await refresh()
            // the pair's other direction next, unless this one was declined
            if ok, let pair = downloading { next(pair) } else { downloading = nil }
        }
    }

    /// One row per pair: its two languages as short badges (UA ⇄ PT; the pair in use filled blue, "In Use"
    /// beside it; the names are in the pickers, and VoiceOver reads them here), and at the right: ✓ both directions here, Download (one or both missing), Not
    /// available where Apple doesn't translate it, or a spinner.
    private func row(_ pair: String) -> some View {
        let l = Bridge.pairLangs(pair)
        let dirs = Self.directions(pair).map { states[$0.0 + ">" + $0.1] ?? .checking }
        let inUse = pair == service.translatePair
        return HStack(spacing: 12) {
            HStack(spacing: 4) {
                badge(l[0], filled: inUse)
                Image(systemName: "arrow.left.arrow.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                badge(l[1], filled: inUse)
            }
            if inUse {
                Text("In Use").font(.footnote.weight(.medium)).foregroundStyle(Color.brand)
            }
            Spacer(minLength: 8)
            Group {
                if downloading == pair || dirs.contains(.checking) {
                    ProgressView().controlSize(.small)
                } else if dirs.allSatisfy({ $0 == .installed }) {
                    Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.green)
                        .accessibilityLabel("Works offline")
                } else if dirs.contains(.unsupported) {
                    Text("Not available").font(.footnote).foregroundStyle(.tertiary)
                } else {
                    Button("Download") { downloading = pair; next(pair) }
                        .font(.footnote.weight(.semibold))
                        // a plain capsule: glass is for the controls floating above content, not a list's rows
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                        .disabled(downloading != nil)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(l.map(Bridge.languageName).joined(separator: " ⇄ "))
    }

    /// a language's short code in a small capsule: blue for the pair in use
    private func badge(_ lang: String, filled: Bool) -> some View {
        Text(verbatim: Bridge.shortName(lang))
            .font(.caption.weight(.bold))
            .monospaced()
            .foregroundStyle(filled ? Color.white : Color.primary)
            .frame(width: 30, height: 22)
            .background(filled ? Color.brand : Color.primary.opacity(0.08), in: .capsule)
    }

    /// Apple's download sheet for the pair's next missing direction; none left: done.
    private func next(_ pair: String) {
        guard let d = Self.directions(pair).first(where: { states[$0.0 + ">" + $0.1] == .missing }) else {
            downloading = nil
            return
        }
        download = .init(source: Locale.Language(identifier: d.0), target: Locale.Language(identifier: d.1))
    }

    private func refresh() async {
        let availability = LanguageAvailability()
        for pair in pairs {
            for (from, to) in Self.directions(pair) {
                let status = await availability.status(from: Locale.Language(identifier: from),
                                                       to: Locale.Language(identifier: to))
                states[from + ">" + to] = switch status {
                case .installed: .installed
                case .supported: .missing
                default: .unsupported
                }
            }
        }
    }
}
