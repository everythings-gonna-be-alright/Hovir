import Foundation
import Testing
@testable import Hovir

/// The natural voice asks "was I stopped or replaced?" before each sentence it synthesizes. It used to ask the main
/// thread (DispatchQueue.main.sync), so a busy main thread stalled the voice, and a main thread waiting on the voice's
/// queue would have frozen the app. RequestCounter answers from any thread without waiting for the main one.
struct RequestCounterTests {
    @Test func aNewRequestMakesTheOldOneStale() {
        let requests = RequestCounter()
        let first = requests.next()
        #expect(requests.isCurrent(first))
        let second = requests.next()
        #expect(!requests.isCurrent(first))
        #expect(requests.isCurrent(second))
        requests.next()   // stop
        #expect(!requests.isCurrent(second))
    }

    /// Read from the voice's queue while the main thread is blocked: answered at once, not after the main thread.
    @Test @MainActor func answersWhileTheMainThreadIsBusy() async {
        let requests = RequestCounter()
        let mine = requests.next()
        let answered = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            _ = requests.isCurrent(mine)
            answered.signal()
        }
        // the main thread stays busy here (as in a heavy SwiftUI update): the answer must come anyway
        #expect(answered.wait(timeout: .now() + 2) == .success)
    }

    @Test func manyThreadsAtOnce() async {
        let requests = RequestCounter()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<8 {
                group.addTask { for _ in 0..<1000 { let n = requests.next(); _ = requests.isCurrent(n) } }
            }
        }
        #expect(requests.isCurrent(8000))
    }
}
