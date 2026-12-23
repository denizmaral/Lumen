import Foundation

/// The log-lux scale the whole pipeline works in: log10(lux + 1), so 0 lux is 0.
/// The sensor's noise is roughly multiplicative; here it is additive and
/// near-constant, which is what justifies a linear filter and a linear curve.
enum LogLux {
    static func from(lux: Double) -> Double { log10(max(lux, 0) + 1) }
    static func toLux(_ logLux: Double) -> Double { pow(10, logLux) - 1 }
}

/// Estimates the true ambient log-lux from noisy sensor reads with a robust
/// scalar Kalman filter.
///
/// The measurement is the window *median* (rejects brief spikes); its noise is
/// estimated live from the window's MAD, so the gain adapts on its own: trusting
/// the sensor when it's quiet, smoothing hard when it's noisy.
struct AmbientEstimator {
    /// The estimate in log-lux; nil until the first read.
    private(set) var logLux: Double?

    private var variance = 0.0               // the filter's own uncertainty
    private var window: [Double] = []        // recent log-lux reads, for the noise estimate

    private static let windowSize = 7        // reads kept for the robust noise estimate
    private static let minReadsForNoise = 3  // below this the MAD says nothing
    static let noiseFloor = 0.02             // floor on measurement noise σ (log10-lux)
    private static let initialNoise = 0.08   // assumed σ before the window fills
    private static let madToSigma = 1.4826   // σ of a normal distribution per unit of MAD

    /// Takes one sensor read. `processStd` is how far the true ambient may move
    /// between two reads, in log-lux.
    mutating func update(lux: Double, processStd: Double) {
        window.append(LogLux.from(lux: lux))
        if window.count > Self.windowSize { window.removeFirst() }

        let center = Self.median(window)
        let sigma = window.count >= Self.minReadsForNoise
            ? max(Self.noiseFloor, Self.madToSigma * Self.median(window.map { abs($0 - center) }))
            : Self.initialNoise
        let noise = sigma * sigma

        guard let previous = logLux else {   // the first read seeds the filter
            logLux = center
            variance = noise
            return
        }
        variance += processStd * processStd              // predict (random-walk model)
        let gain = variance / (variance + noise)
        logLux = previous + gain * (center - previous)   // correct toward the median
        variance *= 1 - gain
    }

    /// Starts from a single read, for when a target is needed before the next tick.
    mutating func seed(lux: Double) {
        self = AmbientEstimator()
        logLux = LogLux.from(lux: lux)
        variance = Self.initialNoise * Self.initialNoise
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2)
            ? (sorted[middle - 1] + sorted[middle]) / 2
            : sorted[middle]
    }
}
