import SwiftUI
import Translation

/// Installs the language packs the first time a pair is chosen (so the keyboard can translate offline too),
/// and has the phrase feed translate again when the pair changes. The translating itself is PhraseFeed's.
struct LiveTranslation: ViewModifier {
    @EnvironmentObject private var service: DictationService
    @State private var download: TranslationSession.Configuration?
    @State private var step = 0

    func body(content: Content) -> some View {
        content
            .onChange(of: service.translatePair, initial: true) {
                prepare(0)
                PhraseFeed.shared.retranslate()
            }
            // the system sheet that downloads Ukrainian/English packs (once); then translation is offline
            // one pack download per direction: uk->en first, then en->uk
            .translationTask(download) { session in
                try? await session.prepareTranslation()
                if step == 0 { prepare(1) } else { PhraseFeed.shared.retranslate() }
            }
    }

    private func prepare(_ step: Int) {
        let langs = Bridge.pairLangs(service.translatePair)
        guard langs.count == 2 else { return }
        self.step = step
        let (a, b) = step == 0 ? (langs[0], langs[1]) : (langs[1], langs[0])
        download = .init(source: Locale.Language(identifier: a), target: Locale.Language(identifier: b))
    }
}

/// Small coloured capsule with a language's short name ("UA", "EN"); every language has its own colour.
struct LanguageChip: View {
    let code: String
    var faded = false

    var body: some View {
        Text(Bridge.shortName(code))
            .font(.caption2.weight(.bold))
            .monospaced()
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.language(code).opacity(faded ? 0.5 : 1), in: .capsule)
            .accessibilityLabel(Locale.current.localizedString(forLanguageCode: code) ?? code)
    }
}

/// One phrase of the translation feed: language chip + text, and under it the translation with its own chip.
struct PhraseRow: View {
    let phrase: Phrase
    /// words not final yet, shown after an open phrase
    var trailing = ""
    var showTranslation = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            LanguageChip(code: phrase.lang, faded: !phrase.closed)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 4 }
            VStack(alignment: .leading, spacing: Space.xs) {
                (Text(phrase.text)
                    + Text(trailing.isEmpty ? "" : " " + trailing).foregroundStyle(.secondary))
                    .font(.transcriptSmall)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .topTrailing) { status }
                if showTranslation, let t = phrase.translation, let to = phrase.target {
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        LanguageChip(code: to, faded: !phrase.done)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                        Text(t)
                            .font(.body.weight(.medium))
                            .foregroundStyle(Color.language(to))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button {
                            Speaker.shared.speak(t, lang: to)
                        } label: {
                            Image(systemName: "speaker.wave.2.fill")
                                .font(.footnote)
                                .foregroundStyle(Color.language(to))
                                .frame(width: 28, height: 28)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Read aloud")
                    }
                }
            }
        }
        .padding(.vertical, Space.xs)
        .animation(.smooth(duration: 0.25), value: phrase)
    }

    /// proofreading in progress, then a mark when the language model changed something
    @ViewBuilder private var status: some View {
        if phrase.closed && !phrase.done {
            ProgressView().controlSize(.mini).offset(x: Space.l)
        } else if phrase.done && phrase.text != phrase.raw {
            Image(systemName: "wand.and.sparkles")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .offset(x: Space.l)
                .accessibilityLabel("Corrected")
        }
    }
}

/// The translation under the transcript (and in history): brand-tinted card with its target language.
struct TranslationCard: View {
    let text: String
    var target: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Label(target.map { "Translation → \(Bridge.shortName($0))" } ?? "Translation",
                      systemImage: "translate")
                    .font(.label)
                    .foregroundStyle(Color.brand)
                Spacer()
                Button {
                    Speaker.shared.speak(text, lang: target)
                } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.label)
                        .foregroundStyle(Color.brand)
                        .frame(width: 32, height: 32)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Read aloud")
            }
            Text(text)
                .font(.transcriptSmall)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentTransition(.opacity)
                .animation(.smooth(duration: 0.25), value: text)
        }
        .padding(Space.l)
        .background(Color.brandSoft.opacity(0.6), in: .rect(cornerRadius: Radius.card))
    }
}
