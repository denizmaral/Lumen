import AppKit
import Testing
@testable import Lumen

/// The real guard on a fake machine and a virtual clock.
@MainActor @Suite struct DisplayGuardTests {
    let system = FakeSystem()
    let scheduler = VirtualScheduler()

    private func settledGuard() -> DisplayGuard {
        let displayGuard = DisplayGuard(system: system, scheduler: scheduler)
        scheduler.run(for: DisplayGuard.settle)
        #expect(displayGuard.currentHold() == nil)
        return displayGuard
    }

    /// Lumen can be launched, or relaunched by an update, in the middle of a wake.
    @Test func aLaunchStartsWithAQuietPeriod() {
        let displayGuard = DisplayGuard(system: system, scheduler: scheduler)
        #expect(displayGuard.currentHold() == .settling)
        scheduler.run(for: DisplayGuard.settle - 0.1)
        #expect(displayGuard.currentHold() == .settling)
        scheduler.run(for: 0.1)
        #expect(displayGuard.currentHold() == nil)
    }

    @Test func theQuietPeriodRunsFromTheLidOpening() {
        let displayGuard = settledGuard()
        system.isLidClosed = true
        #expect(displayGuard.currentHold() == .lidClosed)
        scheduler.run(for: 3600)
        system.isLidClosed = false
        #expect(displayGuard.currentHold() == .settling)
        scheduler.run(for: DisplayGuard.settle)
        #expect(displayGuard.currentHold() == nil)
    }

    @Test func aWakeIsFollowedByAQuietPeriod() {
        let displayGuard = settledGuard()
        let center = NSWorkspace.shared.notificationCenter
        center.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        #expect(displayGuard.currentHold() == .asleep)
        scheduler.run(for: 10)
        center.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        #expect(displayGuard.currentHold() == .settling)
        scheduler.run(for: DisplayGuard.settle)
        #expect(displayGuard.currentHold() == nil)
    }

    @Test func aMissedUnlockIsNoticedAtTheNextReconcile() {
        system.isSessionLocked = true
        let displayGuard = DisplayGuard(system: system, scheduler: scheduler)
        #expect(displayGuard.currentHold() == .locked)
        system.isSessionLocked = false
        scheduler.run(for: 31)
        #expect(displayGuard.currentHold() == .settling)
        scheduler.run(for: DisplayGuard.settle)
        #expect(displayGuard.currentHold() == nil)
    }

    @Test func noActiveBuiltinIsAHold() {
        let displayGuard = settledGuard()
        system.hasActiveBuiltin = false
        #expect(displayGuard.currentHold() == .noBuiltin)
    }
}
