import Foundation
import Testing
@testable import Lumen

/// Expected values come from the 1.3.0 filter and glide code, run on the same input.
@Suite struct PipelineTests {
    @Test func estimatorMatchesTheOriginalFilter() {
        let reads: [Double] = [120, 131, 118, 2400, 125, 122, 128, 640, 655, 630, 648, 12, 11, 13, 12, 12, 0, 0]
        let expected = [2.082785370316, 2.093776160902, 2.083449178057, 2.096589129252, 2.099562795688,
                        2.095796615778, 2.099520370380, 2.107983127644, 2.109400875405, 2.113082711631,
                        2.739239105475, 2.789735904974, 2.798262207910, 2.799725857228, 2.411907369527,
                        1.530929209905, 1.264115649569, 1.168793997744]
        var estimator = AmbientEstimator()
        for (read, value) in zip(reads, expected) {
            estimator.update(lux: read, processStd: 0.05)
            #expect(abs(estimator.logLux! - value) < 1e-9)
        }
    }

    @Test func glideMatchesTheOriginalAt60FramesPerSecond() {
        let everyTwelfth = [0.300670477818, 0.468964948609, 0.615307557239, 0.721250434041, 0.791478810745,
                            0.835674772250, 0.862549477932, 0.878497872280, 0.887791395854, 0.893131001287,
                            0.896164477904, 0.897872022039, 0.898825859034, 0.899355232975]
        var glide = Glide(at: 0.2, time: 0)
        glide.retarget(to: 0.9, now: 0, smoothTime: 0.6)
        var frames = 0
        while !glide.isSettled {
            frames += 1
            glide.advance(to: Double(frames) / 60, smoothTime: 0.6)
            if frames < 168, frames.isMultiple(of: 12) {
                #expect(abs(glide.output - everyTwelfth[frames / 12 - 1]) < 1e-9)
            }
        }
        #expect(frames == 168)
        #expect(glide.output == 0.9)
    }

    @Test func logLuxRoundTrips() {
        #expect(LogLux.from(lux: 0) == 0)
        #expect(abs(LogLux.toLux(LogLux.from(lux: 412)) - 412) < 1e-9)
    }
}
