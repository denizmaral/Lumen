import Foundation
import Observation
import Sparkle

/// Updates from GitHub releases, through Sparkle. Sparkle owns the daily check, the
/// saved preference, the download, the signature check and the replacement of the app;
/// the feed address and the public key are in Info.plist.
@MainActor
@Observable
final class Updater: NSObject {
    /// A version Lumen can update to, whether it is already downloaded or not.
    var availableVersion: String? { downloaded.version ?? announcedVersion }

    /// Download and install new versions without asking. Sparkle keeps this setting and
    /// offers it in its own window too, so this only follows it.
    private(set) var installsAutomatically = false

    /// False for the bare SwiftPM binary: there is no app bundle to replace.
    var isSupported: Bool { controller != nil }

    private var announcedVersion: String?
    private let downloaded: DeferredInstall
    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var settingObservation: NSKeyValueObservation?

    init(downloaded: DeferredInstall) {
        self.downloaded = downloaded
        super.init()
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self,
                                                      userDriverDelegate: self)
        self.controller = controller
        settingObservation = controller.updater.observe(\.automaticallyDownloadsUpdates, options: .initial) { [weak self] updater, _ in
            MainActor.assumeIsolated { self?.installsAutomatically = updater.automaticallyDownloadsUpdates }
        }
        // The daily check counts from the last one, also across launches, and what that one
        // found is forgotten by then: without this, a waiting update could stay hidden for a day.
        // Known limit: Sparkle counts a check without a network like any other, so after an
        // offline launch the next one is a day later, or at the next launch.
        if controller.updater.automaticallyChecksForUpdates { controller.updater.checkForUpdatesInBackground() }
    }

    func setInstallsAutomatically(_ on: Bool) { controller?.updater.automaticallyDownloadsUpdates = on }

    /// Looks for an update, or shows the one already found, in Sparkle's window.
    func check() { controller?.checkForUpdates(nil) }

    func installAvailable() {
        if downloaded.version != nil { downloaded.installNow() } else { check() }
    }
}

extension Updater: SPUUpdaterDelegate {
    /// Sparkle would wait for the app to quit, which a menu-bar app hardly ever does.
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        downloaded.offer(version: item.displayVersionString, install: immediateInstallHandler)
        return true
    }
}

/// A version found by the daily check shows as a row in Lumen's window; Sparkle's own
/// window only opens when the user asks for it.
extension Updater: @preconcurrency SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,
                                                              andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                   state: SPUUserUpdateState) {
        if !handleShowingUpdate { announcedVersion = update.displayVersionString }
    }

    func standardUserDriverWillFinishUpdateSession() { announcedVersion = nil }
}
