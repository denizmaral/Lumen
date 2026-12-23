import Foundation
import Testing
@testable import Lumen

@Suite struct SchedulerTests {
    /// The timer is already due when it is cancelled, which is when 1.3.0 could still
    /// run a step it had queued.
    @MainActor @Test func cancelledWorkNeverRunsEvenWhenItWasDue() {
        let scheduler = RunLoopScheduler()
        var ran: [String] = []
        var second: ScheduledWork?
        let first = scheduler.schedule(at: scheduler.now + 0.01, tolerance: 0) {
            ran.append("first")
            second?.cancel()
        }
        second = scheduler.schedule(at: scheduler.now + 0.011, tolerance: 0) { ran.append("second") }
        Thread.sleep(forTimeInterval: 0.03)      // both are due before the run loop turns
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        withExtendedLifetime(first) {}
        #expect(ran == ["first"])
    }
}
