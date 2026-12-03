import Testing
@testable import Hovir

/// The download island: everything downloading as one number, weighted by size; else a failure; else nothing.
@MainActor
struct DownloadIslandTests {
    private func state(_ n: NaturalVoice.Status, _ h: HolosVoice.Status) -> DownloadIsland.Phase? {
        DownloadIsland.state(natural: n, holos: h)
    }

    @Test func hiddenWhenNothingDownloadsOrFailed() {
        #expect(state(.installed, .notInstalled) == nil)
        #expect(state(.notInstalled, .installed) == nil)
    }

    @Test func oneVoiceIsItsOwnProgress() {
        #expect(state(.installed, .downloading(0.4)) == .downloading(0.4))
    }

    /// Both at once: the bigger download counts for more.
    @Test func bothWeightedBySize() {
        let n = Double(NaturalVoice.downloadMB), h = Double(HolosVoice.downloadMB)
        guard case .downloading(let p) = state(.downloading(1), .downloading(0)) else { Issue.record(); return }
        #expect(abs(p - n / (n + h)) < 1e-9)
    }

    /// A failure shows, but not while the other voice is still downloading (its progress shows first).
    @Test func failureShowsOnceNothingDownloads() {
        #expect(state(.failed("offline"), .installed) == .failed)
        #expect(state(.installed, .failed("offline")) == .failed)
        #expect(state(.failed("offline"), .downloading(0.5)) == .downloading(0.5))
    }
}
