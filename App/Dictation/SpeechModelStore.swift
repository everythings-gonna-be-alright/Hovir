import Foundation

/// Downloads the speech models for more languages (SpeechModel), on request: the gzipped model from tinyasr's
/// pinned commit, checked against its SHA-256 (NaturalVoice.fetch), unpacked into the App Group container (the
/// keyboard reads it there), out of iCloud backups. en-ru-uk is inside the app and never downloaded.
@MainActor
final class SpeechModelStore: ObservableObject {
    static let shared = SpeechModelStore()

    enum Status: Equatable { case notInstalled, downloading(Double), installed, failed(String) }

    @Published private(set) var status: [SpeechModel: Status] = [:]

    private init() { refresh() }

    func refresh() {
        for m in SpeechModel.allCases where !(status[m].map { if case .downloading = $0 { true } else { false } } ?? false) {
            status[m] = m.isInstalled ? .installed : .notInstalled
        }
    }

    func status(of m: SpeechModel) -> Status { status[m] ?? (m.isInstalled ? .installed : .notInstalled) }

    func download(_ m: SpeechModel) {
        guard !m.bundled else { return }
        if case .downloading = status(of: m) { return }
        status[m] = .downloading(0)
        Task {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("\(m.rawValue)-\(UUID().uuidString).tzf.gz")
            defer { try? FileManager.default.removeItem(at: tmp) }
            do {
                try await NaturalVoice.fetch(m.remote, to: tmp, sha256: m.sha256) { [weak self] p in
                    self?.status[m] = .downloading(min(p * 0.95, 0.95))
                }
                try FileManager.default.createDirectory(at: SpeechModel.directory, withIntermediateDirectories: true)
                let dest = SpeechModel.directory.appendingPathComponent(m.fileName)
                let part = dest.appendingPathExtension("part")
                try await Task.detached { try Gunzip.file(tmp, to: part) }.value
                // the multilingual keyboard doesn't get all the new languages (too many at once): the iPhone's own
                // joins it (with English) if this download brought it; the others are switched on in Settings ›
                // Keyboard › Multilang Languages. Pinned before the model lands; a set chosen by hand stays as it is.
                Bridge.keyboardLanguages = Bridge.keyboardLanguagesAfterDownload(
                    chosen: Bridge.keyboardLanguages, preferred: Locale.preferredLanguages,
                    offered: Bridge.typingLanguagesAll, downloaded: m.languages)
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.moveItem(at: part, to: dest)
                // downloaded again on request: kept out of iCloud backups
                var dir = SpeechModel.directory
                var values = URLResourceValues(); values.isExcludedFromBackup = true
                try? dir.setResourceValues(values)
                status[m] = .installed
                // the iPhone's own language arrived (a French iPhone, French): the app dictates in it, unless a
                // language was chosen (Automatic only hears Ukrainian and English)
                if let own = Bridge.downloadableLocalLanguage(preferred: Locale.preferredLanguages),
                   m.languages.contains(own), DictationService.shared.langs.isEmpty {
                    DictationService.shared.langs = own
                }
            } catch {
                status[m] = .failed(error.localizedDescription)
            }
        }
    }

    func delete(_ m: SpeechModel) {
        guard !m.bundled else { return }
        try? FileManager.default.removeItem(at: SpeechModel.directory.appendingPathComponent(m.fileName))
        status[m] = .notInstalled
    }
}
