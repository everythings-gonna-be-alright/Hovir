import SwiftUI

/// One phrase as the user sees it: a sentence (or a run of words in one language) with its language,
/// proofread once it is finished, then translated.
struct Phrase: Identifiable, Equatable {
    let id = UUID()
    let utterance: Int
    /// as recognized
    var raw: String
    /// what is shown: `raw`, then the proofread text
    var text: String
    /// "uk" / "en": from the script for Ukrainian/English, else the recognizer's language
    var lang: String
    var closed = false
    var translation: String?
    var target: String?
    /// closed and translated as recognized (what gets spoken right away; may still be polished)
    var translated = false
    /// closed, proofread and translated: final
    var done = false
}

/// The transcript as a sequence of phrases. A phrase ends at a sentence end (the recognizer's end-of-turn head),
/// when the language changes, or when the utterance ends. While translation is on the phrases of every
/// utterance stay, like a conversation, until Clear; without it each utterance starts a new page.
/// Live: the open phrase is translated as it grows. Finished: proofread (Proofreader), then translated again.
@MainActor
final class PhraseFeed: ObservableObject {
    static let shared = PhraseFeed()

    @Published private(set) var phrases: [Phrase] = []
    /// words not final yet, after the last phrase
    @Published private(set) var partial = ""
    @Published private(set) var translationError: String?
    /// phrases of earlier utterances are hidden (Clear, or a new page without translation)
    @Published private(set) var shownFrom = 0

    private var utterance = 0
    private var translateUtterance = true
    private var liveTask: Task<Void, Never>?

    var visible: [Phrase] { phrases.filter { $0.utterance >= shownFrom } }
    var isEmpty: Bool { visible.isEmpty && partial.isEmpty }
    private var translating: Bool { translateUtterance && !Bridge.translatePair.isEmpty }

    /// Plain text of what is shown (Copy / Share / the mini bar).
    var text: String { Self.join(visible.map(\.text) + [partial]) }
    var translatedText: String { Self.join(visible.compactMap(\.translation)) }

    // MARK: events from DictationService (main thread)

    /// translate: false for keyboard utterances (typed as said).
    func begin(utterance: Int, translate: Bool = true) {
        self.utterance = utterance
        translateUtterance = translate
        partial = ""
        if !translating { shownFrom = utterance }
        purge()
        Proofreader.shared.prewarm()
    }

    func commit(_ words: String, detected: String) {
        let words = words.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return }
        partial = ""
        let script = Self.lang(of: words, detected: detected)
        if let i = openIndex, script == nil || script == phrases[i].lang {
            phrases[i].raw = Self.join([phrases[i].raw, words])
            phrases[i].text = phrases[i].raw
            translateLive(phrases[i].id)
        } else {
            closeOpen()
            let lang = script ?? (detected.isEmpty ? "en" : detected)
            phrases.append(Phrase(utterance: utterance, raw: words, text: words, lang: lang))
            translateLive(phrases[phrases.count - 1].id)
        }
    }

    func partial(_ words: String) { partial = words }

    /// Over Recognizer.sentenceEnd: the sentence ended (tinyasr ends it at the same confidence).
    func endOfTurn(_ p: Double) { if p > Recognizer.sentenceEnd { closeOpen() } }

    /// Utterance `u` is over; returns its phrases once each is proofread and translated.
    func endUtterance(_ u: Int) async -> [Phrase] {
        partial = ""
        if u == utterance { closeOpen() }
        return await wait(u) { $0.done }
    }

    /// Utterance `u`'s phrases once each has its first translation (before proofreading): for speaking it
    /// without waiting for the language model. endUtterance must have been called (it closes the last phrase).
    func translatedPhrases(_ u: Int) async -> [Phrase] {
        await wait(u) { $0.translated }
    }

    private func wait(_ u: Int, until ready: (Phrase) -> Bool) async -> [Phrase] {
        let deadline = Date().addingTimeInterval(20)
        while phrases.contains(where: { $0.utterance == u && !ready($0) }), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(30))
        }
        return phrases.filter { $0.utterance == u }
    }

    /// Drops one phrase (a wrong recognition or translation) from the feed, and so from Copy and Share.
    /// A phrase still being processed just disappears; its pending work finds nothing to update.
    /// The last phrase the user removed, and where it was, until Undo or the next removal.
    @Published private(set) var lastRemoved: (phrase: Phrase, index: Int)?

    /// The translation conversation now on screen; a new one starts at Clear or when translation is turned on.
    private(set) var session = UUID()

    func newSession() {
        commitRemoval()
        session = UUID()
    }

    func remove(_ id: UUID) {
        commitRemoval()
        guard let i = phrases.firstIndex(where: { $0.id == id }) else { return }
        lastRemoved = (phrases.remove(at: i), i)
    }

    func undoRemove() {
        guard let (p, i) = lastRemoved else { return }
        phrases.insert(p, at: min(i, phrases.count))
        lastRemoved = nil
    }

    /// The Undo moment passed: the removal is final, History forgets the phrase too.
    func forgetRemoved() { commitRemoval() }

    private func commitRemoval() {
        // nothing to forget: no change (setting nil again still told every observer, redrawing the main screen)
        guard let r = lastRemoved else { return }
        HistoryStore.shared.removePhrase(r.phrase.id)
        lastRemoved = nil
    }

    #if DEBUG
    /// HOVIR_DEMO_FEED=1: a sample conversation, for simulator screenshots.
    func demo(plain: Bool = false, ukrainian: Bool = false, lang: String = "en") {
        if plain {
            var x = Phrase(utterance: 0, raw: "", text: "", lang: ukrainian ? "uk" : "en")
            x.closed = true; x.done = true
            x.text = ukrainian
                ? "Привіт, Ганно! Я запізнююся хвилин на десять, на мосту жахливий затор. Замов мені флет-вайт, я буду ще до початку зустрічі."
                : "Hi Anna! I'm running about ten minutes late, the traffic on the bridge is terrible. Order me a flat white and I'll be there before the meeting starts."
            x.raw = x.text
            phrases = [x]; shownFrom = 0
            return
        }
        func p(_ t: String, _ l: String, _ tr: String, _ to: String, done: Bool = true) -> Phrase {
            var x = Phrase(utterance: 0, raw: t, text: t, lang: l)
            x.closed = true; x.translation = tr; x.target = to; x.translated = true; x.done = done
            return x
        }
        // DemoContent: Ukrainian ⇄ English (en), or that language ⇄ English
        let talk = DemoContent.of(lang).talk
        let first = talk[0].1
        phrases = talk.map { p($0.0, $0.1, $0.2, $0.1 == first ? "en" : first) }
        shownFrom = 0
    }
    #endif

    func clear() {
        newSession()
        shownFrom = utterance + 1
        partial = ""
        translationError = nil
        purge()
    }

    /// The pair changed: translate what is shown again.
    func retranslate() {
        translationError = nil
        for p in visible where p.closed { process(p.id, proofread: false) }
        if let i = openIndex { translateLive(phrases[i].id) }
    }

    // MARK: processing

    private var openIndex: Int? {
        guard let i = phrases.indices.last, !phrases[i].closed, phrases[i].utterance == utterance else { return nil }
        return i
    }

    private func closeOpen() {
        guard let i = openIndex else { return }
        phrases[i].closed = true
        liveTask?.cancel()
        process(phrases[i].id, proofread: true)
    }

    /// The open phrase's translation while it grows (debounced: commits come several times a second).
    private func translateLive(_ id: UUID) {
        liveTask?.cancel()
        guard translating else { return }
        liveTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let p = phrase(id) else { return }
            let t = await translate(p.text, lang: p.lang)
            guard !Task.isCancelled else { return }
            update(id) { if !$0.closed, let t { $0.translation = t.text; $0.target = t.to } }
        }
    }

    /// Translate what was recognized first (fast: spoken right away), then proofread, and only if the text
    /// changed translate again. The listener doesn't wait for the language model.
    private func process(_ id: UUID, proofread: Bool) {
        Task {
            guard let p = phrase(id) else { return }
            if translating {
                let t = await translate(p.text, lang: p.lang)
                update(id) { $0.translation = t?.text; $0.target = t?.to; $0.translated = true }
            } else {
                update(id) { $0.translation = nil; $0.target = nil; $0.translated = true }
            }
            if proofread, let p = phrase(id) {
                let fixed = await Proofreader.shared.fix(p.raw, lang: p.lang)
                if fixed != p.text {
                    update(id) { $0.text = fixed }
                    if translating {
                        let t = await translate(fixed, lang: p.lang)
                        update(id) { $0.translation = t?.text ?? $0.translation; $0.target = t?.to ?? $0.target }
                    }
                }
            }
            update(id) { $0.done = true }
        }
    }

    private func translate(_ text: String, lang: String) async -> (text: String, to: String)? {
        guard let dir = Bridge.direction(text: text, detected: lang, pair: Bridge.translatePair) else { return nil }
        do {
            let t = try await Translator.shared.translate(text, from: dir.from, to: dir.to)
            translationError = nil
            return t == text ? nil : (t, dir.to)
        } catch {
            translationError = Translator.isAvailable ? "Download the language in the translate menu.".localized : error.localizedDescription
            return nil
        }
    }

    private func phrase(_ id: UUID) -> Phrase? { phrases.first { $0.id == id } }

    private func update(_ id: UUID, _ change: (inout Phrase) -> Void) {
        guard let i = phrases.firstIndex(where: { $0.id == id }) else { return }
        change(&phrases[i])
    }

    /// Hidden phrases are kept only until they are done (history still needs them).
    private func purge() {
        phrases.removeAll { $0.utterance < shownFrom && $0.done }
    }

    /// "uk" for Cyrillic, "en" for Latin letters, nil for no letters (punctuation, digits).
    /// A phrase's language by its letters: Cyrillic is Ukrainian; Latin is the pair's Latin-script side (Portuguese
    /// in Ukrainian ⇄ Portuguese), or with two Latin languages the recognizer's (`detected`); nil with no letters.
    static func lang(of text: String, detected: String = "", pair: String = Bridge.translatePair) -> String? {
        var latin = false
        for s in text.unicodeScalars {
            if (0x0400...0x04FF).contains(s.value) { return "uk" }
            if (0x41...0x5A).contains(s.value) || (0x61...0x7A).contains(s.value) || (0xC0...0x24F).contains(s.value) {
                latin = true
            }
        }
        guard latin else { return nil }
        let sides = Bridge.pairLangs(pair).filter { $0 != "uk" }
        if sides.count == 1 { return sides[0] }
        return sides.contains(detected) ? detected : sides.first ?? "en"
    }

    private static func join(_ parts: [String]) -> String {
        parts.filter { !$0.isEmpty }.joined(separator: " ")
    }
}
