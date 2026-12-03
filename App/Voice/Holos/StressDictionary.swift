import Foundation

/// The Ukrainian stress dictionary (ukrainian-word-stress's stress.trie, MIT, 12.6 MB), shared by both voices:
/// HolosTTS needs it, and the natural voice (Supertonic) reads Ukrainian with stress marks too.
/// Downloaded from its source on GitHub (pinned commit) with either voice, not shipped in the app.
enum StressDictionary {
    static let commit = "d5b37ea0abe9711930d9c3b0b13edec5a0675512"
    /// stress.trie's SHA-256 at that commit (checked after download: DownloadIntegrity)
    static let sha256 = "c84b7add428b9fc1698b3abdac5a13f53361114d687eaa9b5e6116f1ca4fbbec"
    static let remote = URL(string: "https://raw.githubusercontent.com/patriotyk/ukrainian-word-stress/\(commit)/ukrainian_word_stress/data/stress.trie")!

    nonisolated static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("UkrainianStress/stress.trie")
    }

    nonisolated static var isInstalled: Bool { FileManager.default.fileExists(atPath: url.path) }

    @MainActor private static var fetching: Task<Void, Error>?

    /// Downloads it once (concurrent callers share the one download). An earlier HolosTTS install's copy is
    /// moved here instead of downloading it again.
    @MainActor static func ensure(progress: @escaping @MainActor (Double) -> Void = { _ in }) async throws {
        if isInstalled { return }
        let old = HolosVoice.dir.appendingPathComponent("stress.trie")
        if FileManager.default.fileExists(atPath: old.path) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? FileManager.default.moveItem(at: old, to: url)) != nil { return }
        }
        if let fetching { return try await fetching.value }
        let task = Task { @MainActor in
            try await NaturalVoice.fetch(remote, to: url, sha256: sha256, progress: progress)
            var dir = url.deletingLastPathComponent()
            var values = URLResourceValues(); values.isExcludedFromBackup = true
            try? dir.setResourceValues(values)
        }
        fetching = task
        defer { fetching = nil }
        try await task.value
    }

    nonisolated static func delete() { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
}
