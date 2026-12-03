import CryptoKit
import Foundation

/// Every file Hovir downloads (the voices, the stress dictionary) is checked against the SHA-256 of the exact
/// version it was built and tested with, before it's used: a pinned revision says which file to ask for, the hash
/// proves that's what arrived (not a corrupted or altered copy). Hashes from the hosts' own records (Hugging Face's
/// LFS object IDs; small files hashed after checking their git blob IDs at the pinned commit).
enum DownloadIntegrity {
    struct Mismatch: LocalizedError {
        let file: String
        var errorDescription: String? {
            String(format: "%@ didn't download correctly. Try again.".localized, file)
        }
    }

    /// The file's SHA-256 (lowercase hex), read in 1 MB pieces: the voices' models are hundreds of MB.
    nonisolated static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Throws Mismatch (and deletes the file) unless its SHA-256 is the expected one. Off the main thread.
    static func verify(_ url: URL, sha256 expected: String, name: String) async throws {
        let actual = try await Task.detached(priority: .utility) { try sha256(of: url) }.value
        guard actual == expected.lowercased() else {
            try? FileManager.default.removeItem(at: url)
            throw Mismatch(file: name)
        }
    }
}
