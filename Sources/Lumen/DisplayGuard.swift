import AppKit
import CoreGraphics
import IOKit

/// The machine state the guard decides on. Reading it asks WindowServer and the
/// IORegistry only, never DisplayServices or DDC, so it's safe during a wake.
@MainActor
protocol SystemStateReading {
    var isLidClosed: Bool { get }
    var isSessionLocked: Bool { get }
    var areDisplaysAsleep: Bool { get }
    var hasActiveBuiltin: Bool { get }
}

@MainActor
struct SystemState: SystemStateReading {
    private let rootDomain = IOServiceGetMatchingService(kIOMainPortDefault,
                                                         IOServiceMatching("IOPMrootDomain"))

    /// False if there's no lid or the read fails.
    var isLidClosed: Bool {
        guard rootDomain != 0 else { return false }
        return IORegistryEntryCreateCFProperty(rootDomain, "AppleClamshellState" as CFString,
                                               kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Bool ?? false
    }

    var isSessionLocked: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    var areDisplaysAsleep: Bool { CGDisplayIsAsleep(CGMainDisplayID()) != 0 }
    var hasActiveBuiltin: Bool { DisplayBrightness.builtinDisplayID != nil }
}

/// Decides when Lumen must leave the displays alone.
///
/// Wake is the risky moment: macOS is retraining the display links and running
/// HDCP and DSC setup over the same AUX channel DDC uses, while loginwindow makes
/// its own DisplayServices calls. So Lumen goes quiet when the displays go to
/// sleep and stays quiet until the session is unlocked and the display setup has
/// been still for `settle` seconds. The hold is armed on the way *into* sleep, not
/// on wake, because a hung wake may never deliver its notifications.
@MainActor
final class DisplayGuard: NSObject {
    enum Hold: String {
        case asleep = "display asleep"
        case locked = "screen locked"
        case lidClosed = "lid closed"
        case noBuiltin = "built-in display off"
        case settling = "waiting for displays"
    }

    /// Called when a notification may have changed `currentHold()`.
    var onChange: (() -> Void)?

    /// How long the display link may need after a change: HDCP finishes ~2s after lid-open.
    nonisolated static let settle: TimeInterval = 5
    private let reconcileEvery: TimeInterval = 30
    private var systemAsleep = false
    private var displaysAsleep = false
    private var locked = false
    private var quietUntil = -TimeInterval.infinity
    private var nextReconcile = -TimeInterval.infinity
    private var lidWasClosed = false

    private let system: SystemStateReading
    private let scheduler: Scheduler

    init(system: SystemStateReading, scheduler: Scheduler) {
        self.system = system
        self.scheduler = scheduler
        super.init()

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(systemWillSleep),
                              name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(systemDidWake),
                              name: NSWorkspace.didWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(screensDidSleep),
                              name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(screensDidWake),
                              name: NSWorkspace.screensDidWakeNotification, object: nil)

        // `.deliverImmediately`: AppKit suspends distributed notifications for
        // inactive apps, and a menu-bar app is never the active one.
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(self, selector: #selector(screenDidLock),
                                name: .init("com.apple.screenIsLocked"), object: nil,
                                suspensionBehavior: .deliverImmediately)
        distributed.addObserver(self, selector: #selector(screenDidUnlock),
                                name: .init("com.apple.screenIsUnlocked"), object: nil,
                                suspensionBehavior: .deliverImmediately)

        NotificationCenter.default.addObserver(self, selector: #selector(displaysReconfigured),
                                               name: NSApplication.didChangeScreenParametersNotification,
                                               object: nil)

        reconcile()     // after the observers, so a change in between isn't lost
        restartSettle() // a launch can fall into a wake it saw no notification of
    }

    /// Why the displays are off limits right now, or nil if they're safe to touch.
    /// A hard hold and every clearing notification push the settle deadline, so
    /// the quiet period always runs from the moment the last blocker cleared.
    func currentHold() -> Hold? {
        if systemAsleep || displaysAsleep || locked, scheduler.now >= nextReconcile { reconcile() }

        // No notification announces the lid, and timers can be stretched, so
        // catch the opening itself instead of relying on the last poll's deadline.
        let lidClosed = system.isLidClosed
        if lidWasClosed, !lidClosed { restartSettle() }
        lidWasClosed = lidClosed

        let hard: Hold? = systemAsleep || displaysAsleep ? .asleep
            : locked ? .locked
            : lidClosed ? .lidClosed
            : !system.hasActiveBuiltin ? .noBuiltin
            : nil
        if let hard {
            restartSettle()
            return hard
        }
        return scheduler.now < quietUntil ? .settling : nil
    }

    /// Re-reads the real sleep and lock state, so a notification that never
    /// arrived can't hold Lumen until relaunch. Asks WindowServer only, never
    /// DisplayServices or DDC, so it's safe during wake.
    func reconcile() {
        nextReconcile = scheduler.now + reconcileEvery
        let wasBlocked = systemAsleep || displaysAsleep || locked
        displaysAsleep = system.areDisplaysAsleep
        systemAsleep = systemAsleep && displaysAsleep     // awake displays mean an awake system
        locked = system.isSessionLocked
        if wasBlocked, !(systemAsleep || displaysAsleep || locked) { restartSettle() }
    }

    private func restartSettle() {
        quietUntil = scheduler.now + Self.settle
    }

    // MARK: - Notifications

    /// The notification is the news; the state `reconcile` reads can lag it. So
    /// hold off the next reconcile, or it could clear the flag just set.
    private func armed() {
        nextReconcile = scheduler.now + reconcileEvery
        onChange?()
    }

    @objc private func systemWillSleep() { systemAsleep = true; armed() }
    @objc private func systemDidWake() { systemAsleep = false; restartSettle(); onChange?() }
    @objc private func screensDidSleep() { displaysAsleep = true; armed() }
    @objc private func screensDidWake() {
        displaysAsleep = false
        systemAsleep = false        // covers a missed didWake
        restartSettle()
        onChange?()
    }
    @objc private func screenDidLock() { locked = true; armed() }
    @objc private func screenDidUnlock() { locked = false; restartSettle(); onChange?() }
    @objc private func displaysReconfigured() { restartSettle(); onChange?() }
}
