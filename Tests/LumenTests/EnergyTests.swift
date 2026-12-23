import Foundation
import Testing
@testable import Lumen

/// What the loop costs in steady but noisy light, and that saving frames costs no speed.
@MainActor @Suite struct EnergyTests {
    /// Noise in log10-lux: from a quarter of the estimator's noise floor (0.02) to just
    /// above the noise it assumes before it has measured any (0.08).
    nonisolated static let noises = [0.005, 0.02, 0.05, 0.1]
    private static let duration: TimeInterval = 600

    @Test(arguments: BrightnessProfile.allProfiles, noises)
    func aTickWritesNoMoreThanItsSpeedNeeds(profile: BrightnessProfile, noise: Double) {
        let rig = Rig(enabled: true)
        rig.controller.profile = profile
        rig.scheduler.run(for: 30)
        rig.sensor.noise = noise
        for _ in 0..<Int(Self.duration / BrightnessController.controlInterval) {
            let before = rig.panel.writes.count
            var speed = rig.plannedSpeed
            rig.scheduler.onFire = { speed = max(speed, rig.plannedSpeed) }
            rig.scheduler.run(for: BrightnessController.controlInterval)
            let limit = 1 + BrightnessController.controlInterval * speed / Glide.frameStep
            #expect(Double(rig.panel.writes.count - before) <= limit.rounded(.up))
        }
    }

    @Test(arguments: BrightnessProfile.allProfiles, noises)
    func steadyLightNeedsAFifthOfTheWritesOfAFixed60FramesPerSecond(profile: BrightnessProfile, noise: Double) {
        let rig = Rig(enabled: true)
        rig.controller.profile = profile
        rig.scheduler.run(for: 30)
        let before = rig.panel.writes.count
        rig.sensor.noise = noise
        rig.scheduler.run(for: Self.duration)
        let writes = rig.panel.writes.count - before
        let sensor = FakeSensor(lux: 300)
        sensor.noise = noise
        let fixed = FixedRateLoop(profile: profile, startLux: 300).run(sensor, for: Self.duration).writes
        print("writes in 10 min, \(profile.name), noise \(noise): \(writes) instead of \(fixed)")
        #expect(writes * 5 <= fixed)
    }

    /// A lamp and then the room light go on, and both go off again.
    @Test(arguments: BrightnessProfile.allProfiles)
    func aRealRoomIsFollowedLikeAtAFixedRateWithFewerWrites(profile: BrightnessProfile) {
        let rig = Rig(enabled: true)
        rig.scheduler.lateness = 0.002
        rig.sensor.lux = Double(realRoom[0])
        rig.controller.profile = profile
        rig.scheduler.run(for: 30)
        let before = rig.panel.writes.count
        let fixed = FixedRateLoop(profile: profile, startLux: Double(realRoom[0]))
            .run(FakeSensor(trace: realRoom), for: Double(realRoom.count) * BrightnessController.controlInterval)
        rig.sensor.trace = realRoom
        let levels = realRoom.map { _ in
            rig.scheduler.run(for: BrightnessController.controlInterval)
            return rig.panel.level
        }
        // Half a control tick apart at most: a tick's motion at the highest speed seen.
        let fastestTick = zip(fixed.levels, fixed.levels.dropFirst()).map { abs($1 - $0) }.max()!
        let apart = zip(levels, fixed.levels).map { abs($0 - $1) }.max()!
        print("real room, \(profile.name): \(rig.panel.writes.count - before) writes instead of \(fixed.writes), at most \(apart) apart, fastest tick \(fastestTick)")
        #expect(apart <= fastestTick / 2)
        #expect(rig.panel.writes.count - before < fixed.writes)
    }

    /// Switching the light off must feel as fast as with a frame exactly every 1/60 s, also
    /// on timers that fire late and with frames that take time.
    @Test(arguments: BrightnessProfile.allProfiles, [(0.0, 0.0), (0.002, 0), (0.002, 0.003), (0.008, 0.003)])
    func aDarkRoomIsFollowedAsFastAsAtAFixedRate(profile: BrightnessProfile, delays: (late: Double, work: Double)) {
        let dark = 2.0, close = 0.02
        let target = profile.level(forLogLux: LogLux.from(lux: dark), lift: 0)
        let rig = Rig(enabled: true)
        rig.scheduler.lateness = delays.late
        rig.scheduler.workTime = delays.work
        rig.controller.profile = profile
        rig.scheduler.run(for: 30)
        rig.sensor.lux = dark
        let ticks = Int(60 / BrightnessController.controlInterval)
        let levels = (0..<ticks).map { _ in
            rig.scheduler.run(for: BrightnessController.controlInterval)
            return rig.panel.level
        }
        let fixed = FixedRateLoop(profile: profile, startLux: 300).run(FakeSensor(lux: dark), for: 60).levels
        let arrival = levels.firstIndex { abs($0 - target) < close }
        let fixedArrival = fixed.firstIndex { abs($0 - target) < close }
        #expect(arrival != nil && fixedArrival != nil)
        #expect(arrival ?? .max <= (fixedArrival ?? 0) + 1)
    }
}

private extension Rig {
    var plannedSpeed: Double { controller.glide?.peakSpeed(smoothTime: controller.profile.displayTau) ?? 0 }
}

/// The same estimator and glide, but with a frame every 1/60 s until the glide has
/// settled, as in 1.3.0.
@MainActor
private struct FixedRateLoop {
    let profile: BrightnessProfile
    let startLux: Double

    func run(_ sensor: FakeSensor, for duration: TimeInterval) -> (writes: Int, levels: [Double]) {
        let frame = 1.0 / 60
        var estimator = AmbientEstimator(), now = 0.0, writes = 0, levels: [Double] = []
        for _ in 0..<30 { estimator.update(lux: startLux, processStd: profile.processStd) }
        var glide = Glide(at: profile.level(forLogLux: estimator.logLux!, lift: 0), time: now)
        for _ in 0..<Int(duration / BrightnessController.controlInterval) {
            estimator.update(lux: sensor.read()!, processStd: profile.processStd)
            glide.retarget(to: profile.level(forLogLux: estimator.logLux!, lift: 0), now: now,
                           smoothTime: profile.displayTau)
            for _ in 0..<Int(BrightnessController.controlInterval / frame) {
                now += frame
                guard !glide.isSettled else { continue }
                glide.advance(to: now, smoothTime: profile.displayTau)
                writes += 1
            }
            levels.append(glide.output)
        }
        return (writes, levels)
    }
}

/// Lux on every 0.4 s control tick, recorded with the built-in sensor of an M5 Pro
/// MacBook Pro in a dark room.
private let realRoom = [
    54, 97, 96, 95, 94, 94, 93, 93, 93, 93, 92, 92, 91, 90, 90, 90, 90, 90,
    89, 90, 83, 124, 198, 264, 260, 249, 248, 246, 243, 242, 243, 243, 243, 243, 243, 243,
    242, 242, 236, 229, 227, 224, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10,
    10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10,
    10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10,
]
