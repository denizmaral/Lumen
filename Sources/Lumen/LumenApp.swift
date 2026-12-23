import AppKit
import SwiftUI

/// Hides the Dock icon so Lumen lives only in the menu bar.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

@main
struct LumenApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var controller: BrightnessController
    @State private var loginItem = LoginItem()
    @State private var updater: Updater
    @State private var menuBar = MenuBarSettings(settings: UserDefaults.standard)

    init() {
        let scheduler = RunLoopScheduler()
        let controller = BrightnessController(
            sensor: AmbientLightSensor(), display: DisplayBrightness(), external: ExternalDisplay(),
            displayGuard: DisplayGuard(system: SystemState(), scheduler: scheduler),
            scheduler: scheduler, settings: UserDefaults.standard)
        // An open window, Lumen's or the updater's, is a moment somebody would notice.
        let downloaded = DeferredInstall(scheduler: scheduler) {
            controller.canRelaunch && NSApp.keyWindow == nil
        }
        _controller = State(initialValue: controller)
        _updater = State(initialValue: Updater(downloaded: downloaded))
    }

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environment(controller)
                .environment(loginItem)
                .environment(updater)
                .environment(menuBar)
        } label: {
            MenuBarLabel(controller: controller, settings: menuBar, updater: updater)
        }
        .menuBarExtraStyle(.window)
    }
}

/// A view of its own, so a new reading redraws the icon and not the whole app.
private struct MenuBarLabel: View {
    let controller: BrightnessController
    let settings: MenuBarSettings
    let updater: Updater

    var body: some View {
        let style = settings.shownStyle
        // An HStack becomes the status item's own image and title, which macOS aligns.
        HStack {
            Image(nsImage: MenuBarIcon(style: style, status: controller.status, reading: controller.reading,
                                       hasUpdate: updater.availableVersion != nil).image)
            if settings.showsPercent, !style.drawing.showsPercent, let reading = controller.reading {
                Text(verbatim: "\(reading.percent)%").monospacedDigit()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Lumen")
        .accessibilityValue([controller.status.sentence,
                             controller.reading.map { "screen \($0.percent) %, room \($0.luxText) lux" },
                             updater.availableVersion.map { "version \($0) is available" }]
            .compactMap { $0 }.joined(separator: ", "))
    }
}
