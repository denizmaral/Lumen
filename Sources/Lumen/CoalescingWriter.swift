import Foundation
import os

/// Feeds a slow device the latest requested value and skips the ones in between,
/// so it never runs behind the requests.
///
/// The request lives outside the queue the writes run on: a value that arrives
/// during a write replaces the one waiting instead of lining up behind it.
final class CoalescingWriter: @unchecked Sendable {
    private struct State {
        var requested: Int?
        var written: Int?
        var failures = 0             // in a row
        var isDraining = false
        var isStopped = false
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let queue: DispatchQueue
    private let spacing: TimeInterval
    private let retryInterval: TimeInterval
    private let maxFailures: Int
    private let write: @Sendable (Int) -> Bool

    /// `write` runs on `queue`, returns whether the device took the value, and is
    /// followed by a pause of `spacing` seconds, or `retryInterval` if it failed. After
    /// `maxFailures` in a row the writer gives up: a device that never takes a write
    /// must not keep the bus and the CPU awake.
    init(queue: DispatchQueue, spacing: TimeInterval, retryInterval: TimeInterval, maxFailures: Int,
         write: @escaping @Sendable (Int) -> Bool) {
        self.queue = queue
        self.spacing = spacing
        self.retryInterval = retryInterval
        self.maxFailures = maxFailures
        self.write = write
    }

    var hasGivenUp: Bool { state.withLock { $0.failures >= maxFailures } }

    func request(_ value: Int) {
        let mustStart = state.withLock { state in
            state.requested = value
            guard !state.isStopped, !state.isDraining, value != state.written else { return false }
            state.isDraining = true
            return true
        }
        if mustStart { queue.async { self.drain() } }
    }

    /// Ends all writes for good. One already under way still finishes.
    func stop() {
        state.withLock { $0.isStopped = true }
    }

    private func drain() {
        while let value = nextValue() {
            let succeeded = write(value)
            state.withLock { state in
                if succeeded {
                    state.written = value
                    state.failures = 0
                } else {
                    state.failures += 1
                    if state.failures >= maxFailures { state.isStopped = true }
                }
            }
            Thread.sleep(forTimeInterval: succeeded ? spacing : retryInterval)
        }
    }

    private func nextValue() -> Int? {
        state.withLock { state in
            guard !state.isStopped, let value = state.requested, value != state.written else {
                state.isDraining = false
                return nil
            }
            return value
        }
    }
}
