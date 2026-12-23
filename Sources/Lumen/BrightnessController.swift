import CoreGraphics
import Foundation
import Observation
import os

/// Drives the loop: `AmbientEstimator` turns sensor reads into an ambient level, the
/// active profile maps that to a target brightness, and `Glide` eases the screen
/// toward it. Detects manual changes and backs off so it never fights the user.
@MainActor
@Observable
final class BrightnessController {
    /// What Lumen is doing right now.
    enum Status: Equatable {
        case unavailable                     // no light sensor or no brightness control
        case off
        case held(DisplayGuard.Hold)         // the displays are off limits
        case paused                          // the user changed the brightness by hand
        case following
    }

    // MARK: - Settings

    var enabled: Bool {
        didSet {
            guard enabled != oldValue else { return }
            settings.set(enabled, forKey: Keys.enabled)
            enabled ? start() : stop()
        }
    }

    var profile: BrightnessProfile {
        didSet {
            guard profile != oldValue else { return }
            settings.set(profile.id, forKey: Keys.profile)
            restart()
        }
    }

    /// Persistent brightness "lift" for the active profile: a flat offset added to the
    /// curve, within ±`maxBias`. Each profile remembers its own.
    var bias: Double {
        get { biasByProfile[profile.id] ?? 0 }
        set {
            guard newValue != bias else { return }
            biasByProfile[profile.id] = newValue
            settings.set(biasByProfile, forKey: Keys.bias)
            retargetNow()
        }
    }

    /// Whether to mirror the computed brightness to external monitor(s) via DDC.
    var mirrorExternal: Bool {
        didSet {
            guard mirrorExternal != oldValue else { return }
            settings.set(mirrorExternal, forKey: Keys.mirrorExternal)
            guard mayTouchDisplays else { return }
            findMonitors()                   // also gives a monitor that stopped answering a new chance
            mirror()
        }
    }

    let availableProfiles = BrightnessProfile.allProfiles
    let maxBias = 0.20                       // slider range for the persistent lift (±)
    let boostAmount = 0.20                   // initial lift when you tap Boost

    // MARK: - Live state

    /// The live values; nil while there are none (off, held, or no sensor).
    private(set) var reading: Reading?
    private(set) var externalNames: [String] = []
    /// A monitor doesn't react to Lumen's brightness commands.
    private(set) var externalFailed = false

    /// Why Lumen is leaving the displays alone; nil while it may use them, or is off.
    private var hold: DisplayGuard.Hold?
    private var pauseEnd: TimeInterval?
    private var boostEnd: TimeInterval?
    private var biasByProfile: [String: Double]

    var status: Status {
        if !isAvailable { return .unavailable }
        if !enabled { return .off }
        if let hold { return .held(hold) }
        return pauseEnd == nil ? .following : .paused
    }

    /// Seconds until a running Boost has decayed; nil when none is running.
    var boostRemaining: TimeInterval? { boostEnd.map { max(0, $0 - scheduler.now) } }
    var canBoost: Bool { isAvailable && mayTouchDisplays }

    var isAvailable: Bool { sensor != nil && display.isAvailable }
    var hasExternal: Bool { !externalNames.isEmpty }

    /// Quitting now would lose nothing the user is in the middle of.
    var canRelaunch: Bool {
        guard boostEnd == nil else { return false }
        switch status {
        // Passing states: Lumen goes on by itself soon, or the machine is asleep.
        case .held(.settling), .held(.asleep), .held(.locked), .paused: return false
        // Can last for as long as the Mac is docked. The new process starts with a
        // settling guard, so it is as careful as this one.
        case .held(.lidClosed), .held(.noBuiltin), .unavailable, .off, .following: return true
        }
    }

    // MARK: - Machinery

    @ObservationIgnored private let sensor: LightSensing?
    @ObservationIgnored private let display: PanelControlling     // built-in, via DisplayServices
    @ObservationIgnored private let external: ExternalMirroring   // third-party monitors, via DDC/CI
    @ObservationIgnored private let displayGuard: DisplayHolding
    @ObservationIgnored private let scheduler: Scheduler
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let log = Logger(subsystem: "com.denizmaral.Lumen", category: "guard")

    @ObservationIgnored private var controlWork: ScheduledWork?   // slow loop: estimate + target
    @ObservationIgnored private var controlDue: TimeInterval = 0
    @ObservationIgnored private var glideWork: ScheduledWork?     // frames in between, while it moves fast

    @ObservationIgnored private var estimator = AmbientEstimator()
    /// The screen's motion, from a level really read from it; nil until there is one.
    @ObservationIgnored private(set) var glide: Glide?
    /// The last level the screen accepted, or was found at.
    @ObservationIgnored private var lastWritten = 0.0
    /// The display the DisplayServices path drives: pinned to the built-in, not whatever
    /// macOS calls "main". Refreshed each tick so it survives display reconfiguration.
    @ObservationIgnored private var displayID: CGDirectDisplayID = kCGNullDirectDisplay

    nonisolated static let controlInterval: TimeInterval = 0.4        // sensor sampling + estimate cadence
    /// Lets macOS share our wakeups: a tenth of the interval, as Apple advises for `Timer`.
    private static let controlTolerance = controlInterval / 10
    private static let manualOverrideDelta = 0.06   // brightness jump that signals "user touched it"
    private static let pauseDuration: TimeInterval = 90
    private static let boostWindow: TimeInterval = 20 * 60        // Boost fully decays over this

    private enum Keys {
        static let enabled = "lumen.enabled"
        static let profile = "lumen.profile"
        static let bias = "lumen.bias"
        static let mirrorExternal = "lumen.mirrorExternal"
    }

    init(sensor: LightSensing?, display: PanelControlling, external: ExternalMirroring,
         displayGuard: DisplayHolding, scheduler: Scheduler, settings: SettingsStore) {
        self.sensor = sensor
        self.display = display
        self.external = external
        self.displayGuard = displayGuard
        self.scheduler = scheduler
        self.settings = settings

        let savedProfile = settings.object(forKey: Keys.profile) as? String
        profile = BrightnessProfile.allProfiles.first { $0.id == savedProfile } ?? .adaptive
        biasByProfile = settings.object(forKey: Keys.bias) as? [String: Double] ?? [:]
        mirrorExternal = settings.object(forKey: Keys.mirrorExternal) as? Bool ?? true
        enabled = settings.object(forKey: Keys.enabled) as? Bool ?? false

        externalNames = external.screenNames
        displayGuard.onChange = { [weak self] in self?.displaysChanged() }
        if enabled { start() }               // observers don't fire during init
    }

    // MARK: - Lifecycle

    /// The condition for every call that reaches a display: reading or writing the
    /// panel, looking up monitors, writing to them.
    private var mayTouchDisplays: Bool { enabled && hold == nil }

    private func start() {
        displayGuard.reconcile()
        hold = displayGuard.currentHold()
        logHold(from: nil)
        if mayTouchDisplays { findMonitors() }
        restart()
        controlDue = scheduler.now
        scheduleControl()
    }

    private func stop() {
        controlWork?.cancel()
        controlWork = nil
        stopGlide()
        external.suspend()
        externalFailed = false
        glide = nil
        hold = nil
        pauseEnd = nil
        boostEnd = nil
        refreshReading()
    }

    /// Starts over from the screen's current level, with nothing left of an earlier
    /// pause or Boost.
    private func restart() {
        guard enabled else { return }
        pauseEnd = nil
        boostEnd = nil
        estimator = AmbientEstimator()
        adoptScreenLevel()
        retargetNow()
    }

    /// Takes the level the screen has now as the starting point. Does nothing during a
    /// hold or on a failed read; the control tick tries again.
    private func adoptScreenLevel() {
        guard mayTouchDisplays, let id = display.activeID, let actual = display.get(id) else { return }
        displayID = id
        rest(at: actual)
    }

    private func rest(at level: Double) {
        stopGlide()
        glide = Glide(at: level, time: scheduler.now)
        lastWritten = level
        mirror()
    }

    // MARK: - Holds

    private func displaysChanged() {
        let names = external.screenNames
        if names != externalNames { externalNames = names }
        refreshHold()
        refreshReading()
    }

    /// Asks the guard again and handles entering or leaving a hold. The guard only
    /// counts while Lumen is on: when off there is nothing to hold back.
    private func refreshHold() {
        guard enabled else { return }
        let previous = hold
        let next = displayGuard.currentHold()
        guard next != previous else { return }
        hold = next
        logHold(from: previous)
        if previous == nil {
            stopGlide()
            glide?.halt()
            external.suspend()
        } else if next == nil {
            // The estimate from before the hold says nothing about the room now. The
            // level is kept: if the screen moved during the hold, the next tick sees a
            // manual change and backs off.
            estimator = AmbientEstimator()
            findMonitors()
            mirror()
        }
    }

    private func logHold(from previous: DisplayGuard.Hold?) {
        guard hold != previous else { return }
        log.notice("hold \(previous?.rawValue ?? "none", privacy: .public) -> \(self.hold?.rawValue ?? "none", privacy: .public)")
    }

    // MARK: - Boost and pause

    /// Kick a temporary brightness boost that decays to zero over `boostWindow`.
    func boost() {
        guard canBoost else { return }
        pauseEnd = nil                       // an explicit "brighten now" ends a pause
        boostEnd = scheduler.now + Self.boostWindow
        retargetNow()
    }

    func cancelBoost() {
        boostEnd = nil
        retargetNow()                        // ease back down right away
    }

    /// Goes back to following the light after a manual change.
    func resume() {
        pauseEnd = nil
        retargetNow()
    }

    private func endWhatHasExpired() {
        if let end = pauseEnd, scheduler.now >= end { pauseEnd = nil }
        if let end = boostEnd, scheduler.now >= end { boostEnd = nil }
    }

    /// If the screen is not where we last put it, the user moved it: take their level
    /// and back off. Returns true if that happened.
    private func pauseIfMoved(actual: Double) -> Bool {
        guard glide != nil, abs(actual - lastWritten) > Self.manualOverrideDelta else { return false }
        pauseEnd = scheduler.now + Self.pauseDuration
        rest(at: actual)
        return true
    }

    // MARK: - Control tick (slow: estimate ambient → set target)

    private func scheduleControl() {
        controlDue = max(controlDue + Self.controlInterval, scheduler.now)
        controlWork = scheduler.schedule(at: controlDue, tolerance: Self.controlTolerance) { [weak self] in
            self?.controlTick()
            self?.scheduleControl()
        }
    }

    private func controlTick() {
        endWhatHasExpired()
        refreshHold()
        if external.hasGivenUp != externalFailed { externalFailed.toggle() }
        defer { refreshReading() }
        guard mayTouchDisplays, let id = display.activeID else { return }
        displayID = id
        if glide == nil { adoptScreenLevel() }
        guard glide != nil, let lux = sensor?.read() else { return }
        estimator.update(lux: lux, processStd: profile.processStd)

        guard let actual = display.get(id), !pauseIfMoved(actual: actual) else { return }
        if pauseEnd == nil {
            retarget()
        } else {
            rest(at: actual)                 // leave the user's level alone, but stay in step with it
        }
    }

    /// Retargets after a user action instead of waiting for the next control tick.
    private func retargetNow() {
        guard mayTouchDisplays, glide != nil, pauseEnd == nil else { return }
        if estimator.logLux == nil, let lux = sensor?.read() { estimator.seed(lux: lux) }
        retarget()
        refreshReading()
    }

    /// Target = the profile's level + the decaying Boost. Boost is weighted toward the
    /// dark end (it adds most when the level is low) so bright rooms stay calm.
    private func retarget() {
        guard let logLux = estimator.logLux else { return }
        let level = profile.level(forLogLux: logLux, lift: bias)
        let boost = boostAmount * (boostRemaining ?? 0) / Self.boostWindow
        glide?.retarget(to: level + boost * (1 - level), now: scheduler.now, smoothTime: profile.displayTau)
        showGlide(frameDue: scheduler.now)
    }

    private func refreshReading() {
        var next: Reading?
        if mayTouchDisplays, glide != nil, let logLux = estimator.logLux {
            next = reading?.updated(logLux: logLux, level: lastWritten)
                ?? Reading(logLux: logLux, level: lastWritten)
        }
        if next != reading { reading = next }
    }

    // MARK: - Glide (fast: ease toward the target)

    /// Puts the glide's present level on the screen and plans the next frame. The control
    /// tick is a frame too, so a timer is only needed while the screen moves too fast to
    /// wait for it. `frameDue` is when the present frame was planned.
    private func showGlide(frameDue: TimeInterval) {
        stopGlide()
        guard let glide else { return }
        if glide.output != lastWritten {
            // A refused write stays outstanding; the next frame or tick tries again.
            if display.set(glide.output, display: displayID) { lastWritten = glide.output }
            mirror()
        }
        let interval = glide.frameInterval(smoothTime: profile.displayTau)
        guard interval < Self.controlInterval else { return }
        let due = max(frameDue + interval, scheduler.now)
        glideWork = scheduler.schedule(at: due, tolerance: 0) { [weak self] in
            self?.glideFrame(due: due)
        }
    }

    private func stopGlide() {
        glideWork?.cancel()
        glideWork = nil
    }

    private func glideFrame(due: TimeInterval) {
        // A failed read ends this glide; the control tick takes it up again.
        guard mayTouchDisplays, let actual = display.get(displayID) else { return }
        defer { refreshReading() }
        if pauseIfMoved(actual: actual) { return }
        glide?.advance(to: scheduler.now, smoothTime: profile.displayTau)
        showGlide(frameDue: due)
    }

    /// Looks the external monitors up if mirroring is on, and lets go of them if not.
    private func findMonitors() {
        if mirrorExternal { external.resolve() } else { external.suspend() }
    }

    /// Brings the external monitor(s) to the screen's level, if mirroring is on.
    private func mirror() {
        guard mayTouchDisplays, mirrorExternal, let glide else { return }
        external.setBrightness(glide.output)
    }
}
