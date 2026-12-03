import SwiftUI
import Translation

/// Installs the language packs when a pair is chosen (so the keyboard can translate offline too), again whenever
/// they may have gone (back in the app; a translation failed: packs removed in iOS Settings meanwhile), and has
/// the phrase feed translate again when the pair changes. The translating itself is PhraseFeed's.
struct LiveTranslation: ViewModifier {
    @EnvironmentObject private var service: DictationService
    @ObservedObject private var feed = PhraseFeed.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var download: TranslationSession.Configuration?
    @State private var step = 0
    /// when the packs were last asked for: a failure asks again only after a minute (declining the sheet
    /// mustn't bring it straight back)
    @State private var asked = Date.distantPast
    /// the user closed Apple's prompt without downloading: not asked again on coming back to the app, only
    /// when the pair changes or a translation fails
    @State private var declined = false

    func body(content: Content) -> some View {
        content
            .onChange(of: service.translatePair, initial: true) { old, new in
                // turning translation on (or to another pair) starts a new conversation in History
                if old != new && !new.isEmpty { PhraseFeed.shared.newSession() }
                declined = false
                prepare(0)
                PhraseFeed.shared.retranslate()
            }
            // packs removed in iOS Settings since: asked for again, only if one is really missing and the user
            // hasn't just declined (Apple's prompt takes the app's presentation: the player couldn't open)
            .onChange(of: scenePhase) { if scenePhase == .active && !declined { prepare(0) } }
            .onChange(of: feed.translationError) {
                if feed.translationError != nil, Date().timeIntervalSince(asked) > 60 { declined = false; prepare(0) }
            }
            // the system sheet that downloads the pair's packs (once); then translation is offline
            // one pack download per direction: the first side's first, then the other's
            .translationTask(download) { session in
                do { try await session.prepareTranslation() } catch { declined = true }
                // sessions made while the packs were missing would keep failing until a relaunch
                Translator.shared.reset()
                if step == 0 && !declined { prepare(1) } else { PhraseFeed.shared.retranslate() }
            }
    }

    private func prepare(_ step: Int) {
        #if DEBUG && targetEnvironment(simulator)
        // no Translation framework in the simulator: its "not supported" sheet would cover screenshots
        if ProcessInfo.processInfo.environment["HOVIR_DEMO_FEED"] != nil { return }
        #endif
        let langs = Bridge.pairLangs(service.translatePair)
        guard langs.count == 2 else { return }
        if step == 0 { asked = Date() }
        let (a, b) = step == 0 ? (langs[0], langs[1]) : (langs[1], langs[0])
        let source = Locale.Language(identifier: a), target = Locale.Language(identifier: b)
        Task {
            // Apple's prompt only for a pack that's missing and can be downloaded: installed (nothing to do) or
            // unsupported (the prompt would only say so) never shows anything
            let status = await LanguageAvailability().status(from: source, to: target)
            guard status == .supported else {
                if step == 0 { prepare(1) }
                return
            }
            self.step = step
            // the same pair again: the task runs again only when its configuration is invalidated
            if download?.source == source, download?.target == target { download?.invalidate() }
            else { download = .init(source: source, target: target) }
        }
    }
}

/// A language's short name ("UA", "EN") in its own colour. Plain coloured text, not a filled capsule: it sits
/// on glass, and Liquid Glass keeps colour sparse and never stacks another surface on top.
/// A language code ("UA", "EN") in the monochrome style of the app: white, or dimmed for the source side.
struct LanguageChip: View {
    let code: String
    var faded = false
    var dim = false

    var body: some View {
        Text(Bridge.shortName(code))
            .font(.caption2.weight(.bold))
            .monospaced()
            .foregroundStyle(dim ? Color.secondary : Color.primary)
            .opacity(faded ? 0.5 : 1)
            .accessibilityLabel(Locale.current.localizedString(forLanguageCode: code) ?? code)
    }
}

/// "UA → EN" in one neutral glass pill: the source dimmed, the target in white.
struct DirectionTag: View {
    let from: String
    let to: String?
    var fromFaded = false
    var toFaded = false

    var body: some View {
        HStack(spacing: 5) {
            LanguageChip(code: from, faded: fromFaded, dim: to != nil)
            if let to {
                Image(systemName: "arrow.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.tertiary)
                LanguageChip(code: to, faded: toFaded)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Color.primary.opacity(0.08), in: .capsule)
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
    }
}

/// One phrase of the translation conversation: a bubble on its language's side (the pair's first language on
/// the left, the other on the right), tinted in that language's colour. The translation is what the other
/// person reads, so it is the big text; the original sits above it, smaller. Until the translation arrives
/// the original is shown big.
struct PhraseBubble: View {
    let phrase: Phrase
    /// words not final yet, shown after an open phrase
    var trailing = ""
    /// true: the bubble sits on the right (the pair's second language)
    var trailingSide = false

    private var translation: String? {
        guard let t = phrase.translation, !t.isEmpty, phrase.target != nil else { return nil }
        return t
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            header
            let original = Text(phrase.text)
                + Text(trailing.isEmpty ? "" : (phrase.text.isEmpty ? "" : " ") + trailing).foregroundStyle(.secondary)
            if let t = translation, let to = phrase.target {
                original
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(t)
                    .font(.transcriptSmall)
                    .foregroundStyle(.primary)
                    .opacity(phrase.done ? 1 : 0.75)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                    .accessibilityLabel(Text(t))
                    .environment(\.locale, Locale(identifier: to))
            } else {
                original
                    .font(.transcriptSmall)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .textSelection(.enabled)
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        // a dark backing under the glass: the record button's light behind the list shows only faintly
        // through a bubble instead of washing over its text
        .background(bubble.fill(Color(uiColor: .systemBackground).opacity(0.62)))
        // neutral Liquid Glass: the language shows in the chips, not as a tint (warm tints turned brown)
        .glass(in: bubble, tint: nil)
        .padding(trailingSide ? .leading : .trailing, Space.xxl)
        .frame(maxWidth: .infinity, alignment: trailingSide ? .trailing : .leading)
        .animation(.smooth(duration: 0.25), value: phrase)
    }

    private var bubble: UnevenRoundedRectangle {
        // the corner on the speaker's side is tighter, like a chat bubble
        let big = Radius.card, small: CGFloat = 6
        return UnevenRoundedRectangle(topLeadingRadius: big, bottomLeadingRadius: trailingSide ? big : small,
                                      bottomTrailingRadius: trailingSide ? small : big, topTrailingRadius: big,
                                      style: .continuous)
    }

    /// UA → EN chips, the proofreading state, and a speak button for the translation.
    private var header: some View {
        HStack(spacing: 5) {
            DirectionTag(from: phrase.lang, to: translation != nil ? phrase.target : nil,
                         fromFaded: !phrase.closed, toFaded: !phrase.done)
            status
            Spacer(minLength: Space.s)
            if let t = translation, let to = phrase.target {
                SpeakButton(text: t, lang: to)
            }
        }
    }

    /// proofreading in progress, then a mark when the language model changed something
    @ViewBuilder private var status: some View {
        if phrase.closed && !phrase.done {
            ProgressView().controlSize(.mini).padding(.leading, Space.xs)
        } else if phrase.done && phrase.text != phrase.raw {
            Image(systemName: "wand.and.sparkles")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.leading, Space.xs)
                .accessibilityLabel("Corrected")
        }
    }
}

/// Reads a translation aloud. At rest a speaker; while the natural voice is generating, a spinner and
/// "Preparing…"; while it plays, moving waves and "Stop" (tap to stop).
struct SpeakButton: View {
    let text: String
    let lang: String
    @ObservedObject private var speaker = Speaker.shared

    private var phase: Speaker.Phase { speaker.isActive(text) ? speaker.phase : .idle }

    var body: some View {
        Button {
            if phase == .idle { Speaker.shared.speak(text, lang: lang) } else { Speaker.shared.stop() }
        } label: {
            HStack(spacing: 6) {
                switch phase {
                case .idle:
                    Image(systemName: "speaker.wave.2.fill")
                case .preparing:
                    ProgressView().controlSize(.mini).tint(.primary)
                    Text("Preparing…")
                case .speaking:
                    Image(systemName: "speaker.wave.3.fill")
                        .symbolEffect(.variableColor.iterative.dimInactiveLayers, isActive: true)
                    Text("Stop")
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, phase == .idle ? 0 : 10)
            .frame(minWidth: 34, minHeight: 30)
            .background(Color.primary.opacity(phase == .idle ? 0.08 : 0.14), in: .capsule)
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
            .contentShape(.capsule)
            .animation(.smooth(duration: 0.2), value: phase)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(phase == .idle ? "Read aloud" : "Stop")
    }
}

/// The translation under a saved dictation (History): in History's own plain style, no glass. A hairline,
/// "Translation → EN" and a speaker, then the text.
struct TranslationCard: View {
    let text: String
    var target: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Divider().padding(.bottom, Space.s)
            HStack {
                Label(target.map { String(format: "Translation → %@".localized, Bridge.shortName($0)) } ?? "Translation".localized,
                      systemImage: "translate")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HistoryView.color(.conversation))
                Spacer()
                Button {
                    Speaker.shared.speak(text, lang: target)
                } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Read aloud")
            }
            Text(text)
                .font(.body)
                .lineSpacing(5)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
