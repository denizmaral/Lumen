import CoreGraphics
import Foundation
@testable import Lumen

/// Runs scheduled work in virtual time, in due order. Real timers fire late and real work
/// takes time; `lateness` and `workTime` do the same here.
@MainActor
final class VirtualScheduler: Scheduler {
    private final class Work: ScheduledWork {
        let due: TimeInterval
        let action: @MainActor () -> Void
        var isCancelled = false
        init(due: TimeInterval, action: @escaping @MainActor () -> Void) { self.due = due; self.action = action }
        func cancel() { isCancelled = true }
    }

    private(set) var now: TimeInterval = 0
    var lateness: TimeInterval = 0
    var workTime: TimeInterval = 0
    var onFire: (() -> Void)?
    private var pending: [Work] = []

    func schedule(at due: TimeInterval, tolerance: TimeInterval,
                  _ work: @escaping @MainActor () -> Void) -> ScheduledWork {
        let item = Work(due: max(due, now) + lateness, action: work)
        pending.append(item)
        return item
    }

    func run(for duration: TimeInterval) {
        let end = now + duration
        while true {
            pending.removeAll { $0.isCancelled }
            guard let next = pending.min(by: { $0.due < $1.due }), next.due <= end else { break }
            pending.removeAll { $0 === next }
            now = max(now, next.due)
            next.action()
            now += workTime
            onFire?()
        }
        now = max(now, end)
    }
}

@MainActor
final class FakeSensor: LightSensing {
    var lux: Double?
    /// Standard deviation of the noise added to every read, in log10-lux.
    var noise = 0.0
    private var random = SplitMix64(state: 1)

    /// Read one by one instead of `lux`; the last value stays.
    var trace: [Int] = []

    init(lux: Double) { self.lux = lux }
    init(trace: [Int]) { self.trace = trace }

    func read() -> Double? {
        if !trace.isEmpty { lux = Double(trace.removeFirst()) }
        guard let lux else { return nil }
        return LogLux.toLux(LogLux.from(lux: lux) + noise * random.normal())
    }
}

@MainActor
final class FakePanel: PanelControlling {
    var isAvailable = true
    var activeID: CGDirectDisplayID? = 1
    var level: Double
    private(set) var reads = 0
    private(set) var writes: [Double] = []
    var refusesWrites = false

    init(level: Double) { self.level = level }

    func get(_ display: CGDirectDisplayID) -> Double? { reads += 1; return level }
    func set(_ value: Double, display: CGDirectDisplayID) -> Bool {
        writes.append(value)
        if refusesWrites { return false }
        level = value
        return true
    }
}

@MainActor
final class FakeExternal: ExternalMirroring {
    /// What is plugged in; `located` is what Lumen has found, as in the real class. Every
    /// call is recorded, also one that would reach no monitor.
    var connected = ["BenQ"]
    private(set) var located: [String] = []
    private(set) var writes: [(monitors: [String], value: Double)] = []
    private(set) var resolveCount = 0
    var hasGivenUp = false

    var screenNames: [String] { connected }
    func resolve() { resolveCount += 1; located = connected; hasGivenUp = false }
    func suspend() { located = [] }
    func setBrightness(_ value: Double) {
        writes.append((located, value))
    }
}

@MainActor
final class FakeGuard: DisplayHolding {
    var onChange: (() -> Void)?
    private(set) var hold: DisplayGuard.Hold?
    func currentHold() -> DisplayGuard.Hold? { hold }
    func reconcile() {}
    func set(_ hold: DisplayGuard.Hold?) { self.hold = hold; onChange?() }
}

@MainActor
final class FakeSystem: SystemStateReading {
    var isLidClosed = false
    var isSessionLocked = false
    var areDisplaysAsleep = false
    var hasActiveBuiltin = true
}

final class FakeSettings: SettingsStore {
    private var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}

/// A controller on fakes, with its own empty settings.
@MainActor
struct Rig {
    let sensor = FakeSensor(lux: 300)
    let panel = FakePanel(level: 0.5)
    let external = FakeExternal()
    let displayGuard = FakeGuard()
    let scheduler = VirtualScheduler()
    let settings = FakeSettings()
    let controller: BrightnessController

    init(enabled: Bool) {
        settings.set(enabled, forKey: "lumen.enabled")
        controller = BrightnessController(sensor: sensor, display: panel, external: external,
                                          displayGuard: displayGuard, scheduler: scheduler,
                                          settings: settings)
    }
}

/// A small seeded generator, so noisy traces are the same on every run.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    /// Box–Muller.
    mutating func normal() -> Double {
        let u = Double.random(in: Double.leastNonzeroMagnitude..<1, using: &self)
        let v = Double.random(in: 0..<1, using: &self)
        return (-2 * log(u)).squareRoot() * cos(2 * .pi * v)
    }
}
