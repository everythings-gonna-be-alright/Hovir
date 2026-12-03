import Foundation
import Testing
@testable import Hovir

/// Downloads are used only when their SHA-256 is the pinned one.
struct DownloadIntegrityTests {
    private func copy(_ name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.copyItem(at: Fixture.url(name), to: url)
        return url
    }

    @Test func hashIsTheFilesSHA256() throws {
        #expect(try DownloadIntegrity.sha256(of: Fixture.url("uk-stress-mini.trie")) == "ac5125e44621751b5df6449327e1bfcf4d124530160ef7e761145d113e764bb3")
    }

    @Test func theRightFileIsKept() async throws {
        let url = try copy("uk-stress-mini.trie")
        try await DownloadIntegrity.verify(url, sha256: "ac5125e44621751b5df6449327e1bfcf4d124530160ef7e761145d113e764bb3", name: "stress.trie")
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    /// A corrupted or altered download: rejected, and nothing is left behind to be used.
    @Test func aDifferentFileIsRejectedAndDeleted() async throws {
        let url = try copy("uk-stress-mini.trie")
        await #expect(throws: DownloadIntegrity.Mismatch.self) {
            try await DownloadIntegrity.verify(url, sha256: String(repeating: "0", count: 64), name: "stress.trie")
        }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}
