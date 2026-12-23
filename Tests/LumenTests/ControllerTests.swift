import Foundation
import Testing
@testable import Lumen

@MainActor @Suite struct ControllerTests {
    // MARK: Off means off

    @Test func togglingTheMirrorWhileOffWritesNothing() {
        let rig = Rig(enabled: false)
        rig.controller.mirrorExternal = false
        rig.controller.mirrorExternal = true
        #expect(rig.external.writes.isEmpty && rig.external.resolveCount == 0)
    }

    @Test func choosingAProfileWhileOffTouchesNoDisplay() {
        let rig = Rig(enabled: false)
        rig.controller.profile = .sensitiveEyes
        rig.scheduler.run(for: 5)
        #expect(rig.external.writes.isEmpty && rig.external.resolveCount == 0)
        #expect(rig.panel.reads == 0 && rig.panel.writes.isEmpty)
    }

    @Test func turningOffStopsEveryWrite() {
        let rig = Rig(enabled: true)
        rig.sensor.lux = 5
        rig.scheduler.run(for: 1)
        rig.controller.enabled = false
        let panel = rig.panel.writes.count, external = rig.external.writes.count
        let lookups = rig.external.resolveCount
        rig.controller.mirrorExternal = false
        rig.controller.mirrorExternal = true
        rig.scheduler.run(for: 10)
        #expect(rig.panel.writes.count == panel)
        #expect(rig.external.writes.count == external && rig.external.resolveCount == lookups)
    }

    // MARK: Holds

    @Test func aHoldTouchesNoDisplayWhateverTheUserDoes() {
        let rig = Rig(enabled: true)
        rig.scheduler.run(for: 2)
        rig.displayGuard.set(.asleep)
        let reads = rig.panel.reads, writes = rig.panel.writes.count
        let external = rig.external.writes.count, lookups = rig.external.resolveCount
        rig.scheduler.run(for: 5)
        rig.controller.profile = .adaptive
        rig.controller.profile = .sensitiveEyes
        rig.controller.bias = 0.1
        rig.controller.boost()
        rig.controller.mirrorExternal.toggle()
        rig.controller.mirrorExternal.toggle()
        rig.controller.enabled = false
        rig.controller.enabled = true
        rig.scheduler.run(for: 5)
        #expect(rig.panel.reads == reads && rig.panel.writes.count == writes)
        #expect(rig.external.writes.count == external)
        #expect(rig.external.resolveCount == lookups)
    }

    @Test func theLoopResumesAfterAHold() {
        let rig = Rig(enabled: true)
        rig.scheduler.run(for: 2)
        rig.displayGuard.set(.locked)
        rig.scheduler.run(for: 5)
        rig.sensor.lux = 5
        rig.displayGuard.set(nil)
        rig.scheduler.run(for: 10)
        #expect(abs(rig.panel.level - rig.controller.profile.level(forLogLux: LogLux.from(lux: 5), lift: 0)) < 0.01)
        #expect(rig.external.writes.last?.value == rig.panel.level)
    }

    // MARK: Monitors

    @Test func aMonitorSwappedWhileOffIsUsedOnceLumenIsOnAgain() {
        let rig = Rig(enabled: true)
        rig.scheduler.run(for: 2)
        rig.controller.enabled = false
        rig.external.connected = ["Dell", "LG"]
        rig.controller.enabled = true
        rig.scheduler.run(for: 2)
        #expect(rig.external.writes.last?.monitors == ["Dell", "LG"])
    }

    @Test func aScreenThatNeverTakesWritesIsNotSearchedForOnEveryTick() {
        let rig = Rig(enabled: true)
        rig.external.connected = []
        rig.external.suspend()
        let lookups = rig.external.resolveCount
        rig.scheduler.run(for: 60)
        #expect(rig.external.resolveCount == lookups)
    }

    @Test func turningTheMirrorOffLetsGoOfTheMonitors() {
        let rig = Rig(enabled: true)
        rig.scheduler.run(for: 2)
        rig.controller.mirrorExternal = false
        #expect(rig.external.located.isEmpty)
        rig.displayGuard.set(.locked)
        rig.displayGuard.set(nil)
        #expect(rig.external.located.isEmpty)
    }

    // MARK: Panel

    /// Nobody touched the screen, so this is no manual change, and the level must still
    /// arrive once the panel takes writes again.
    @Test func aRefusedWriteIsRetriedAndNotTakenForAManualChange() {
        let rig = Rig(enabled: true)
        rig.scheduler.run(for: 5)
        rig.panel.refusesWrites = true
        rig.sensor.lux = 2000
        rig.scheduler.run(for: 10)
        #expect(rig.controller.status == .following)
        #expect(abs(rig.controller.reading!.level - rig.panel.level) < 0.01)
        rig.panel.refusesWrites = false
        rig.scheduler.run(for: 10)
        #expect(rig.panel.level > 0.9)
    }

    // MARK: Profiles

    @Test func choosingTheCurrentProfileAgainKeepsAManualChange() {
        let rig = Rig(enabled: true)
        rig.scheduler.run(for: 5)
        rig.panel.level = 0.95                  // the user turns the brightness up
        rig.scheduler.run(for: 1)
        rig.controller.profile = rig.controller.profile
        rig.scheduler.run(for: 10)
        #expect(rig.panel.level == 0.95)
    }
}

/// What the window and the menu-bar icon are told.
@MainActor @Suite struct ControllerStateTests {
    @Test func thereAreNoReadingsWhileOff() {
        let rig = Rig(enabled: false)
        rig.scheduler.run(for: 5)
        #expect(rig.controller.status == .off)
        #expect(rig.controller.reading == nil)
    }

    @Test func theScreenLevelShowsRightAfterLaunchEvenWithoutAGlide() {
        let rig = Rig(enabled: true)
        rig.panel.level = BrightnessProfile.adaptive.level(forLogLux: LogLux.from(lux: 300), lift: 0)
        rig.controller.enabled = false
        rig.controller.enabled = true
        #expect(rig.panel.writes.isEmpty)
        #expect(rig.controller.reading?.percent == Int((rig.panel.level * 100).rounded()))
    }

    @Test func turningOffClearsAPauseAndTheReadings() {
        let rig = Rig(enabled: true)
        rig.scheduler.run(for: 5)
        rig.panel.level = 0.95
        rig.scheduler.run(for: 1)
        #expect(rig.controller.status == .paused)
        rig.controller.enabled = false
        #expect(rig.controller.status == .off && rig.controller.reading == nil)
    }

    @Test func resumeEndsAPauseAtOnce() {
        let rig = Rig(enabled: true)
        rig.scheduler.run(for: 5)
        rig.panel.level = 0.95
        rig.scheduler.run(for: 1)
        rig.controller.resume()
        rig.scheduler.run(for: 5)
        #expect(rig.controller.status == .following)
        #expect(rig.panel.level < 0.9)
    }

    @Test func aPauseEndsByItself() {
        let rig = Rig(enabled: true)
        rig.scheduler.run(for: 5)
        rig.panel.level = 0.95
        rig.scheduler.run(for: 89)
        #expect(rig.controller.status == .paused)
        rig.scheduler.run(for: 5)
        #expect(rig.controller.status == .following)
    }

    @Test func boostKeepsCountingDownDuringAPause() {
        let rig = Rig(enabled: true)
        rig.scheduler.run(for: 5)
        rig.controller.boost()
        rig.scheduler.run(for: 60)
        rig.panel.level = 0.2
        rig.scheduler.run(for: 30)
        #expect(rig.controller.status == .paused)
        #expect(abs(rig.controller.boostRemaining! - (20 * 60 - 90)) < 0.001)
    }

    @Test func boostEndsDuringAHold() {
        let rig = Rig(enabled: true)
        rig.scheduler.run(for: 5)
        rig.controller.boost()
        rig.displayGuard.set(.asleep)
        rig.scheduler.run(for: 21 * 60)
        #expect(rig.controller.boostRemaining == nil)
    }

    @Test func boostCannotStartWhileTheDisplaysAreOffLimits() {
        let rig = Rig(enabled: true)
        rig.displayGuard.set(.lidClosed)
        rig.controller.boost()
        #expect(!rig.controller.canBoost)
        #expect(rig.controller.boostRemaining == nil)
    }

    @Test func boostBrightensAndDecays() {
        let rig = Rig(enabled: true)
        rig.sensor.lux = 5
        rig.scheduler.run(for: 10)
        let before = rig.panel.level
        rig.controller.boost()
        rig.scheduler.run(for: 10)
        #expect(rig.panel.level > before + 0.1)
        rig.scheduler.run(for: 21 * 60)
        #expect(abs(rig.panel.level - before) < 0.01)
    }

    @Test func liftIsRememberedPerProfile() {
        let rig = Rig(enabled: true)
        rig.controller.bias = 0.1
        rig.controller.profile = .coder
        #expect(rig.controller.bias == 0)
        rig.controller.profile = .adaptive
        #expect(rig.controller.bias == 0.1)
    }

    @Test func aRelaunchWaitsForBoostAndPause() {
        let rig = Rig(enabled: true)
        rig.scheduler.run(for: 5)
        #expect(rig.controller.canRelaunch)
        rig.controller.boost()
        #expect(!rig.controller.canRelaunch)
        rig.controller.cancelBoost()
        rig.scheduler.run(for: 5)
        rig.panel.level = 0.95
        rig.scheduler.run(for: 1)
        #expect(rig.controller.status == .paused && !rig.controller.canRelaunch)
        rig.controller.enabled = false
        #expect(rig.controller.canRelaunch)
    }

    /// A docked Mac keeps its lid closed for days; updates must still reach it.
    @Test(arguments: [(DisplayGuard.Hold.asleep, false), (.locked, false), (.settling, false),
                      (.lidClosed, true), (.noBuiltin, true)])
    func aRelaunchWaitsForPassingHoldsOnly(hold: DisplayGuard.Hold, allowed: Bool) {
        let rig = Rig(enabled: true)
        rig.displayGuard.set(hold)
        #expect(rig.controller.status == .held(hold))
        #expect(rig.controller.canRelaunch == allowed)
    }

    @Test func anUnavailablePanelStillAllowsARelaunch() {
        let rig = Rig(enabled: true)
        rig.panel.isAvailable = false
        #expect(rig.controller.status == .unavailable && rig.controller.canRelaunch)
    }

    @Test func aMonitorThatGaveUpIsReportedAndTheSwitchTriesItAgain() {
        let rig = Rig(enabled: true)
        rig.external.hasGivenUp = true
        rig.scheduler.run(for: 1)
        #expect(rig.controller.externalFailed)
        rig.controller.mirrorExternal = false
        rig.controller.mirrorExternal = true
        rig.scheduler.run(for: 1)
        #expect(!rig.controller.externalFailed)
    }
}

@Suite struct ReadingTests {
    @Test func noiseAroundARoundingBoundaryDoesNotFlicker() {
        var reading = Reading(logLux: 2, level: 0.444)
        for level in [0.4449, 0.4451, 0.4462, 0.4449] {
            reading = reading.updated(logLux: 2.01, level: level)
            #expect(reading == Reading(logLux: 2, level: 0.444))
        }
        #expect(reading.updated(logLux: 2, level: 0.4476).percent == 45)
    }

    @Test func aRealChangeShows() {
        let reading = Reading(logLux: 2, level: 0.4).updated(logLux: 2.5, level: 0.6)
        #expect(reading.logLux == 2.5 && reading.percent == 60)
    }
}

