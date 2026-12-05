import Foundation

/// Which side of a translation pair is speaking, for pairs whose two languages are in different speech models
/// (Ukrainian ⇄ Portuguese: en-ru-uk and en-es-it-pt). tinylid hears the phrase so far and gives each of its 60
/// languages a probability; each side scores what its model recognizes (Ukrainian's side also gets Russian,
/// which tinylid often hears in Ukrainian), leaving out what both models have (English, there). Asked after 1, 2,
/// 5 and 10 s of the phrase, sure enough at 85 %, then 75 %, then 60 % (tinyasr's web demo).
enum LanguageDetection {
    /// seconds of the phrase heard, and the share the stronger side needs then
    static let checkpoints: [(seconds: Double, minShare: Double)] = [(1, 0.85), (2, 0.75), (5, 0.6), (10, 0.6)]

    /// The last checkpoint reached after this much of the phrase, or nil before the first.
    static func checkpoint(after seconds: Double) -> (seconds: Double, minShare: Double)? {
        checkpoints.last { seconds >= $0.seconds }
    }

    /// A pair whose two languages no one model has.
    static func isCrossModel(_ pair: String) -> Bool {
        let l = Bridge.pairLangs(pair)
        return l.count == 2 && SpeechModel.model(forAll: l) == nil
    }

    /// Every language a model recognizes, offered or not (en-ru-uk hears Russian too).
    private static func heard(by m: SpeechModel) -> Set<String> {
        m == .enRuUk ? ["en", "ru", "uk", "be"] : Set(m.languages + (m == .enEsItPt ? ["gl", "ca"] : []))
    }

    /// The side most likely speaking and its share of the two sides' total; nil when the two together are under
    /// 20 % (another language, or one both models have).
    static func verdict(probs: [String: Float], pair: String) -> (side: String, share: Double)? {
        let l = Bridge.pairLangs(pair)
        guard l.count == 2 else { return nil }
        let a = heard(by: SpeechModel.model(for: l[0])), b = heard(by: SpeechModel.model(for: l[1]))
        let onlyA = a.subtracting(b).union([l[0]]), onlyB = b.subtracting(a).union([l[1]])
        let mass = { (set: Set<String>) in Double(set.reduce(Float(0)) { $0 + (probs[$1] ?? 0) }) }
        let ma = mass(onlyA), mb = mass(onlyB), total = ma + mb
        guard total >= 0.2 else { return nil }
        return ma >= mb ? (l[0], ma / total) : (l[1], mb / total)
    }

    /// languages tinylid often hears instead of one we offer (Ukrainian as Russian or Belarusian)
    private static let lookalikes: [String: [String]] = ["uk": ["ru", "be"], "pt": ["gl"], "es": ["ca"]]

    /// Languages of one model (Automatic: Ukrainian and English): the likeliest and its share of their total, each
    /// with its lookalikes that aren't offered themselves; nil when together they are under 20 %.
    static func verdict(probs: [String: Float], among langs: [String]) -> (side: String, share: Double)? {
        let mass = langs.map { l in
            Double(([l] + (lookalikes[l] ?? []).filter { !langs.contains($0) }).reduce(Float(0)) { $0 + (probs[$1] ?? 0) })
        }
        let total = mass.reduce(0, +)
        guard total >= 0.2, let best = mass.indices.max(by: { mass[$0] < mass[$1] }) else { return nil }
        return (langs[best], mass[best] / total)
    }
}
