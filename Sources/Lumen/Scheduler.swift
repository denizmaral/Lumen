import Foundation

/// The clock and the deferred work of the control loop, so tests can run both in
/// virtual time.
@MainActor
protocol Scheduler: AnyObject {
    /// Seconds on a clock that never jumps with the wall clock and keeps counting
    /// through sleep, so it serves frame steps as well as Boost and pause ends.
    var now: TimeInterval { get }

    /// Runs `work` once on the main actor at `due`, or as soon as possible after it. Once
    /// the returned work is cancelled it never runs.
    ///
    /// Timers always fire a little late. A loop that plans from its previous due time
    /// keeps its pace; one that plans from `now` loses that time on every round.
    func schedule(at due: TimeInterval, tolerance: TimeInterval,
                  _ work: @escaping @MainActor () -> Void) -> ScheduledWork
}

@MainActor
protocol ScheduledWork: AnyObject {
    func cancel()
}

/// Main run loop timers. They fire on the main thread, so the work runs inside the
/// callback: there is no hop to a queue where it could outlive a cancel.
@MainActor
final class RunLoopScheduler: Scheduler {
    var now: TimeInterval { TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9 }

    func schedule(at due: TimeInterval, tolerance: TimeInterval,
                  _ work: @escaping @MainActor () -> Void) -> ScheduledWork {
        let timer = Timer(timeInterval: max(0, due - now), repeats: false) { _ in
            MainActor.assumeIsolated(work)
        }
        timer.tolerance = tolerance
        RunLoop.main.add(timer, forMode: .common)   // .common: keep running while a menu tracks
        return TimerWork(timer)
    }

    private final class TimerWork: ScheduledWork {
        private let timer: Timer
        init(_ timer: Timer) { self.timer = timer }
        func cancel() { timer.invalidate() }
    }
}
