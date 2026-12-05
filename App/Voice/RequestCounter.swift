import Foundation

/// Which speak request is the current one, readable from any thread. The natural voice bumps it on the main thread on
/// every speak and stop; its synthesis queue checks it before each sentence and drops the work of an older request.
/// A lock, not the main thread: asking the main thread (DispatchQueue.main.sync) stalled the voice whenever the main
/// thread was busy, and would freeze the app if the main thread ever waited on the voice's queue.
final class RequestCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    /// A new request (or a stop): every earlier one is stale from now on. Returns the new one's number.
    @discardableResult
    func next() -> Int {
        lock.withLock {
            value += 1
            return value
        }
    }

    /// the current request's number
    var current: Int { lock.withLock { value } }

    func isCurrent(_ request: Int) -> Bool {
        lock.withLock { value == request }
    }
}
