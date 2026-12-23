import AppKit
import Observation
import ServiceManagement
import os

/// Lumen's "start at login" state, kept by macOS (SMAppService).
///
/// Registration needs a real `.app` bundle: a bare SwiftPM binary has no main app to
/// register, so there the state is `unavailable`.
@MainActor
@Observable
final class LoginItem {
    enum State { case unavailable, off, on, needsApproval }

    private(set) var state = State.unavailable
    @ObservationIgnored private let log = Logger(subsystem: "com.denizmaral.Lumen", category: "login")

    init() { refresh() }

    /// Reads the state again; the user can change it in System Settings at any time.
    func refresh() {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        switch SMAppService.mainApp.status {
        case .enabled: state = .on
        case .requiresApproval: state = .needsApproval
        default: state = .off
        }
    }

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            log.error("login item update failed: \(error.localizedDescription, privacy: .public)")
        }
        refresh()                            // what macOS made of it, not what was asked
    }

    func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}
