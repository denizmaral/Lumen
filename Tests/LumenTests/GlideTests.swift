import Foundation
import Testing
@testable import Lumen

@Suite struct GlideTests {
    /// Runs a glide on the frames it asks for; returns its levels and how long it took.
    private func run(from start: Double, to target: Double, smoothTime: Double) -> (levels: [Double], time: Double) {
        var glide = Glide(at: start, time: 0)
        glide.retarget(to: target, now: 0, smoothTime: smoothTime)
        var levels = [start], time = 0.0
        while !glide.isSettled, time < 60 {
            time += glide.frameInterval(smoothTime: smoothTime)
            glide.advance(to: time, smoothTime: smoothTime)
            levels.append(glide.output)
        }
        return (levels, time)
    }

    @Test(arguments: BrightnessProfile.allProfiles, [(0.9, 0.2), (0.2, 0.9), (0.5, 0.503)])
    func arrivesWithoutOvershoot(profile: BrightnessProfile, way: (Double, Double)) {
        let (levels, time) = run(from: way.0, to: way.1, smoothTime: profile.displayTau)
        #expect(levels.last == way.1)
        #expect(time < 60)
        let steps = zip(levels, levels.dropFirst()).map { ($1 - $0) * (way.1 > way.0 ? 1 : -1) }
        #expect(steps.allSatisfy { $0 >= 0 })
    }

    /// After a slow stretch the last frame can be long ago. None of that time may count
    /// toward a new, far target.
    @Test func aFarTargetAfterASparseFrameStartsGently() {
        var glide = Glide(at: 0.9, time: 0)
        glide.retarget(to: 0.899, now: 0, smoothTime: 0.6)
        glide.retarget(to: 0.2, now: 0.39, smoothTime: 0.6)
        #expect(glide.output > 0.898)
        glide.advance(to: 0.39 + 1.0 / 60, smoothTime: 0.6)
        #expect(glide.output > 0.89)
    }

    @Test func theFirstFrameAfterIdleStartsNow() {
        var glide = Glide(at: 0.9, time: 0)
        glide.retarget(to: 0.2, now: 3600, smoothTime: 0.6)
        #expect(glide.output == 0.9)
        glide.advance(to: 3600 + 1.0 / 60, smoothTime: 0.6)
        #expect(glide.output > 0.89)
    }

    /// At its highest speed, where a jump would be largest.
    @Test(arguments: BrightnessProfile.allProfiles)
    func aStallDelaysTheGlideInsteadOfMakingItJump(profile: BrightnessProfile) {
        let smoothTime = profile.displayTau
        var glide = Glide(at: profile.ceiling, time: 0), time = 0.0, previous = 0.0, onTime = 0.0
        glide.retarget(to: profile.floor, now: 0, smoothTime: smoothTime)
        repeat {                             // up to the first frame that is no faster
            let before = glide.output
            time += Glide.minFrameInterval
            glide.advance(to: time, smoothTime: smoothTime)
            (previous, onTime) = (onTime, before - glide.output)
        } while onTime > previous
        let before = glide.output
        glide.advance(to: time + 5, smoothTime: smoothTime)
        #expect(before - glide.output <= Glide.maxFramesAtOnce * onTime)
        #expect(before - glide.output > onTime)
        #expect(before - glide.output < 0.035)  // over the same way, 1.3.0 moves 0.017 in one frame
    }

    /// From rest, while it speeds up, and when it is already slowing down.
    @Test(arguments: [(0.9, 0.2), (0.5, 0.503)], [0, 0.3, 1.5])
    func thePeakSpeedIsNeverExceededAndIsReached(way: (Double, Double), lead: Double) {
        let smoothTime = 1.2, step = 0.001
        var glide = Glide(at: way.0, time: 0), time = 0.0
        glide.retarget(to: way.1, now: 0, smoothTime: smoothTime)
        while time < lead {
            time += step
            glide.advance(to: time, smoothTime: smoothTime)
        }
        let peak = glide.peakSpeed(smoothTime: smoothTime)
        var fastest = 0.0
        while !glide.isSettled {
            let before = glide.output
            time += step
            glide.advance(to: time, smoothTime: smoothTime)
            if glide.isSettled { break }     // the last step snaps to the target
            fastest = max(fastest, abs(glide.output - before) / step)
        }
        #expect(abs(fastest / peak - 1) < 0.02)
    }
}
