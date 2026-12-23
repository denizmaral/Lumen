import Foundation

/// The motion of the screen level toward its target: a critically damped follower,
/// which eases with continuous velocity and never overshoots.
///
/// The motion is analytic, so it can be sampled as rarely as it stays smooth: a fast
/// glide needs 60 frames a second, while following slow daylight or sensor noise needs
/// a frame only once the level has moved by `frameStep`. `frameInterval` says when that
/// is.
struct Glide {
    private(set) var target: Double
    /// The level the screen should have at `time`.
    private(set) var output: Double
    private var velocity = 0.0               // brightness per second
    private var time: TimeInterval           // on the `Scheduler` clock

    /// The glide has arrived once it is this close to the target…
    private static let settleDistance = 0.0008
    /// …and slower than this.
    private static let settleVelocity = 0.002
    /// How far one frame may move the screen. Every glide has always ended with a jump of
    /// up to `settleDistance`, so a step of that size is known to be acceptable.
    static let frameStep = settleDistance
    /// The shortest time between frames; faster than a 60 Hz panel shows nothing more.
    static let minFrameInterval: TimeInterval = 1.0 / 60
    /// How many planned frames' motion one frame may show: its own, and that of one missed
    /// frame, the smallest gap there is. Catching up on more at once would be a visible jump.
    static let maxFramesAtOnce = 2.0

    /// At rest on `level`.
    init(at level: Double, time: TimeInterval) {
        target = level
        output = level
        self.time = time
    }

    var isSettled: Bool {
        abs(target - output) <= Self.settleDistance && abs(velocity) <= Self.settleVelocity
    }

    /// Stops where it is.
    mutating func halt() {
        target = output
        velocity = 0
    }

    /// Heads for a new target from `now` on. The way up to `now` still belongs to the
    /// old one.
    mutating func retarget(to newTarget: Double, now: TimeInterval, smoothTime: TimeInterval) {
        advance(to: now, smoothTime: smoothTime)
        target = newTarget
    }

    /// Moves along the glide up to `now`. `smoothTime` is roughly how long it takes to
    /// settle. A late frame catches up, but only within `maxFramesAtOnce`: a stall delays
    /// the glide instead of making the screen jump.
    /// (Thomas Lowe's critically-damped spring, Game Programming Gems 4.)
    mutating func advance(to now: TimeInterval, smoothTime: TimeInterval) {
        let dt = min(now - time, Self.maxFramesAtOnce * frameInterval(smoothTime: smoothTime))
        time = now
        guard !isSettled else { return }     // at rest, and the target is where we are

        let omega = Self.omega(smoothTime)
        let x = omega * dt
        let decay = 1 / (1 + x + 0.48 * x * x + 0.235 * x * x * x)
        let distance = output - target
        let step = (velocity + omega * distance) * dt
        velocity = (velocity - omega * step) * decay
        output = target + (distance + step) * decay

        if isSettled {
            output = target
            velocity = 0
        }
    }

    /// The time in which the screen moves by `frameStep`.
    func frameInterval(smoothTime: TimeInterval) -> TimeInterval {
        max(Self.minFrameInterval, Self.frameStep / peakSpeed(smoothTime: smoothTime))
    }

    /// The highest speed from now until arrival. The velocity of a critically damped glide
    /// is (v - ωbt)·e^(-ωt) with b = v + ω·distance; it peaks at t = (b + v) / (ωb), if that
    /// is still ahead, and is highest now otherwise.
    func peakSpeed(smoothTime: TimeInterval) -> Double {
        let b = velocity + Self.omega(smoothTime) * (output - target)
        guard b != 0, 1 + velocity / b > 0 else { return abs(velocity) }
        return max(abs(velocity), abs(b) * exp(-(1 + velocity / b)))
    }

    private static func omega(_ smoothTime: TimeInterval) -> Double { 2 / smoothTime }
}
