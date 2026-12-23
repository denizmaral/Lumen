import Foundation

/// The live values as the UI shows them. Sensor noise keeps moving the real ones a
/// little; a reading only changes once the difference is worth showing, so nothing
/// flickers and nothing redraws for a change nobody can see.
struct Reading: Equatable {
    private(set) var logLux: Double          // ambient light, on the `LogLux` scale
    private(set) var percent: Int            // screen brightness, 0...100

    /// Ambient changes below the sensor's own noise are not news.
    private static let ambientStep = AmbientEstimator.noiseFloor
    /// How far past the rounding boundary, in percent, the level must be before the
    /// next whole percent shows.
    private static let percentMargin = 0.25

    init(logLux: Double, level: Double) {
        self.logLux = logLux
        percent = Self.percent(level)
    }

    var lux: Double { LogLux.toLux(logLux) }
    var level: Double { Double(percent) / 100 }

    func updated(logLux: Double, level: Double) -> Reading {
        var next = self
        if abs(logLux - self.logLux) >= Self.ambientStep { next.logLux = logLux }
        if abs(level * 100 - Double(percent)) >= 0.5 + Self.percentMargin { next.percent = Self.percent(level) }
        return next
    }

    private static func percent(_ level: Double) -> Int { Int((level * 100).rounded()) }
}
