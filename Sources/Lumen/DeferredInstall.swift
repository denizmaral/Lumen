import Foundation
import Observation

/// An update that is ready to go in. Installing relaunches Lumen, so it waits for a
/// moment when nobody notices, and until then the window offers to do it right away.
@MainActor
@Observable
final class DeferredInstall {
    /// The version waiting to be installed.
    private(set) var version: String?

    @ObservationIgnored private var install: (() -> Void)?
    @ObservationIgnored private var nextLook: ScheduledWork?
    @ObservationIgnored private let scheduler: Scheduler
    @ObservationIgnored private let isQuiet: @MainActor () -> Bool

    private static let lookInterval: TimeInterval = 60
    private static let lookTolerance: TimeInterval = 30      // nothing is urgent about it

    init(scheduler: Scheduler, isQuiet: @escaping @MainActor () -> Bool) {
        self.scheduler = scheduler
        self.isQuiet = isQuiet
    }

    func offer(version: String, install: @escaping () -> Void) {
        self.version = version
        self.install = install
        installIfQuiet()
    }

    func installNow() {
        nextLook?.cancel()
        version = nil
        let install = self.install
        self.install = nil
        install?()
    }

    private func installIfQuiet() {
        nextLook?.cancel()
        if isQuiet() { return installNow() }
        nextLook = scheduler.schedule(at: scheduler.now + Self.lookInterval, tolerance: Self.lookTolerance) { [weak self] in
            self?.installIfQuiet()
        }
    }
}
