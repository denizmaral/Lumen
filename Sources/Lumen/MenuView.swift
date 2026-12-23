import SwiftUI

/// The window under the menu-bar icon.
struct MenuView: View {
    @Environment(BrightnessController.self) private var controller
    @Environment(LoginItem.self) private var loginItem

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HeaderView()
            Card { ReadoutView() }
            ProfilePicker()
            LiftAndBoostView()
            Card { SettingsView() }
            FooterView()
        }
        .padding(16)
        .frame(width: 312)
        .onAppear { loginItem.refresh() }
    }
}

// MARK: - Header

private struct HeaderView: View {
    @Environment(BrightnessController.self) private var controller
    @Environment(MenuBarSettings.self) private var menuBar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var controller = controller
        let icon = MenuBarIcon(style: menuBar.shownStyle, status: controller.status, reading: controller.reading)
        HStack(spacing: 10) {
            IconView(style: icon.style, look: icon.look, box: CGSize(width: 36, height: 36))
                .animation(reduceMotion ? nil : .reading, value: controller.reading)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Lumen").font(.headline)
                Text(controller.status.sentence)
                    .font(.caption)
                    .foregroundStyle(controller.status == .unavailable ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if controller.status == .paused {
                Button("Resume") { controller.resume() }
                    .controlSize(.small)
            }
            Toggle("Adjust brightness automatically", isOn: $controller.enabled)
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }
}

extension Reading {
    /// Two significant digits: the sensor's noise is larger than anything finer.
    var luxText: String { lux.formatted(.number.precision(.significantDigits(1...2))) }
}

extension BrightnessController.Status {
    /// What Lumen is doing, in words.
    var sentence: String {
        switch self {
        case .unavailable: "Light sensor or display control not available"
        case .off: "Off"
        case .held(.asleep): "Paused, the display is asleep"
        case .held(.locked): "Paused, the screen is locked"
        case .held(.lidClosed): "Paused, the lid is closed"
        case .held(.noBuiltin): "Paused, the built-in display is off"
        case .held(.settling): "Waiting for the displays"
        case .paused: "Paused, you changed the brightness"
        case .following: "Following the light in the room"
        }
    }
}

// MARK: - Readout

private struct ReadoutView: View {
    @Environment(BrightnessController.self) private var controller

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                value(controller.reading.map { "\($0.percent)" }, unit: "%", caption: "Brightness")
                Spacer()
                value(controller.reading?.luxText, unit: "lux", caption: "Room light")
            }
            CurveView(profile: controller.profile, lift: controller.bias, reading: controller.reading)
                .frame(height: 92)
        }
    }

    private func value(_ text: String?, unit: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(text ?? "–")
                    .font(.system(.title, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                Text(unit)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .opacity(text == nil ? 0 : 1)
            }
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption)
        .accessibilityValue(text.map { "\($0) \(unit)" } ?? "Not available")
    }
}

// MARK: - Profiles

private struct ProfilePicker: View {
    @Environment(BrightnessController.self) private var controller

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ForEach(controller.availableProfiles) { tile($0) }
            }
            Text(controller.profile.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Profile")
    }

    private func tile(_ profile: BrightnessProfile) -> some View {
        let isSelected = profile == controller.profile
        return Button {
            controller.profile = profile
        } label: {
            VStack(spacing: 5) {
                Image(systemName: profile.symbol)
                    .font(.system(size: 15, weight: .medium))
                    .frame(height: 18)
                    .foregroundStyle(isSelected ? AnyShapeStyle(Color.sun) : AnyShapeStyle(.secondary))
                Text(profile.name)
                    .font(.caption.weight(isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .padding(.horizontal, 4)
            .modifier(TileBackground(isSelected: isSelected, cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityHint(profile.subtitle)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Lift + Boost

private struct LiftAndBoostView: View {
    @Environment(BrightnessController.self) private var controller

    private static let liftStep = 0.02

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Lift")
                Spacer()
                if controller.bias != 0 {
                    Button("Reset") { controller.bias = 0 }
                        .buttonStyle(.plain)
                        .font(.caption)
                        .foregroundStyle(Color.sun)
                }
                Text(controller.bias.formatted(Self.liftFormat))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            LiftSlider(value: lift, range: -controller.maxBias...controller.maxBias)
                .accessibilityLabel("Lift")
                .accessibilityValue(controller.bias.formatted(Self.liftFormat))
            boostButton
        }
    }

    /// Rounded here and not with the slider's `step`, which would draw a mark per step.
    private var lift: Binding<Double> {
        Binding { controller.bias } set: { controller.bias = ($0 / Self.liftStep).rounded() * Self.liftStep }
    }

    private static let liftFormat = FloatingPointFormatStyle<Double>.Percent()
        .precision(.fractionLength(0)).sign(strategy: .always(includingZero: false))

    private var boostButton: some View {
        Button {
            controller.boostRemaining == nil ? controller.boost() : controller.cancelBoost()
        } label: {
            HStack(spacing: 6) {
                if let remaining = controller.boostRemaining {
                    Image(systemName: "bolt.fill").foregroundStyle(Color.sun)
                    Text("Boost ends in")
                    Text(timerInterval: Date.now...Date.now.addingTimeInterval(remaining), countsDown: true)
                        .monospacedDigit()
                    Spacer()
                    Text("Stop").foregroundStyle(.secondary)
                } else {
                    Image(systemName: "bolt")
                    Text("Boost for a while")
                    Spacer()
                    Text(controller.boostAmount.formatted(Self.liftFormat)).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)
        }
        .controlSize(.large)
        .modernButtonStyle()
        .disabled(controller.boostRemaining == nil && !controller.canBoost)
    }
}

/// A slider that fills from its middle, where the system supports it.
private struct LiftSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        if #available(macOS 26, *) {
            Slider(value: $value, in: range, neutralValue: 0) {} minimumValueLabel: { icon("sun.min") } maximumValueLabel: { icon("sun.max") }
                .tint(.sun)
        } else {
            Slider(value: $value, in: range) {} minimumValueLabel: { icon("sun.min") } maximumValueLabel: { icon("sun.max") }
                .tint(.sun)
        }
    }

    private func icon(_ name: String) -> some View { Image(systemName: name).foregroundStyle(.secondary) }
}

// MARK: - Settings

private struct SettingsView: View {
    @Environment(BrightnessController.self) private var controller
    @Environment(LoginItem.self) private var loginItem
    @Environment(Updater.self) private var updater
    @Environment(MenuBarSettings.self) private var menuBar

    var body: some View {
        @Bindable var controller = controller
        @Bindable var menuBar = menuBar
        VStack(alignment: .leading, spacing: 10) {
            IconStylePicker()
            // By the chosen style, not the previewed one: nothing moves under the pointer.
            if !menuBar.style.drawing.showsPercent {
                SwitchRow(title: "Show brightness in menu bar", note: nil, isOn: $menuBar.showsPercent)
            }
            if controller.hasExternal {
                SwitchRow(title: "Mirror to external display", note: monitorNote, isOn: $controller.mirrorExternal)
            }
            if loginItem.state != .unavailable {
                SwitchRow(title: "Start at login", note: nil,
                          isOn: Binding { loginItem.state != .off } set: { loginItem.set($0) })
                if loginItem.state == .needsApproval {
                    ActionRow(text: "macOS needs your approval", action: "Open Settings") { loginItem.openSystemSettings() }
                }
            }
            if updater.isSupported {
                SwitchRow(title: "Update automatically", note: nil,
                          isOn: Binding { updater.installsAutomatically } set: { updater.setInstallsAutomatically($0) })
                if let version = updater.availableVersion {
                    ActionRow(text: "Lumen \(version) is available", action: "Install now") { updater.installAvailable() }
                } else {
                    ActionRow(text: "Version \(Self.version)", action: "Check now") { updater.check() }
                }
            } else {
                Text("Build Lumen.app for start at login and updates")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var monitorNote: String {
        let names = controller.externalNames.formatted(.list(type: .and))
        return controller.externalFailed ? "\(names): not responding to brightness commands" : names
    }

    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
}

private struct IconStylePicker: View {
    @Environment(MenuBarSettings.self) private var menuBar

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Menu bar icon: \(menuBar.shownStyle.name)")
            HStack(spacing: 4) {
                ForEach(IconStyle.allCases) { IconStyleTile(style: $0) }
            }
        }
        .onDisappear { menuBar.endPreview() }    // the window can close under the pointer
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Menu bar icon")
    }
}

/// Shows its style in a dim room. While the pointer is over it, the tile shows what light
/// does to the style, and the menu bar how it looks now.
private struct IconStyleTile: View {
    let style: IconStyle
    @Environment(MenuBarSettings.self) private var menuBar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isPreviewed = menuBar.previewed == style, isSelected = menuBar.style == style
        Button { menuBar.style = style } label: {
            IconView(style: style, look: IconLook(amount: isPreviewed ? 1 : 0.3, isActive: true), box: CGSize(width: 25, height: 15))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.9), value: isPreviewed)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .modifier(TileBackground(isSelected: isSelected, cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .onHover { if $0 { menuBar.preview(style) } else { menuBar.endPreview(of: style) } }
        .accessibilityLabel(style.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct SwitchRow: View {
    let title: String
    let note: String?
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityHidden(true)       // the switch carries both
            Spacer()
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .accessibilityHint(note ?? "")
        }
    }
}

private struct ActionRow: View {
    let text: String
    let action: String
    let perform: () -> Void

    var body: some View {
        HStack {
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button(action, action: perform)
                .buttonStyle(.plain)
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.sun)
        }
    }
}

// MARK: - Footer

private struct FooterView: View {
    var body: some View {
        HStack {
            Text("Made with ❤️ in 🇨🇭 by Deniz Maral")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Spacer()
            Button { NSApplication.shared.terminate(nil) } label: {
                Label("Quit", systemImage: "power")
            }
            .modernButtonStyle()
            .keyboardShortcut("q")
            .accessibilityLabel("Quit Lumen")
        }
    }
}

// MARK: - Building blocks

extension Animation {
    /// From one reading to the next; as long as a control tick, so it ends as the next starts.
    static let reading = Animation.smooth(duration: BrightnessController.controlInterval)
}

/// One of several choices; the selected one is lit.
private struct TileBackground: ViewModifier {
    let isSelected: Bool
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .background(isSelected ? AnyShapeStyle(Color.sun.opacity(0.18)) : AnyShapeStyle(.primary.opacity(0.05)),
                        in: .rect(cornerRadius: cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(Color.sun.opacity(isSelected ? 0.6 : 0)))
            .contentShape(.rect)
    }
}

private struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.05), in: .rect(cornerRadius: 14))
    }
}

private extension View {
    /// Glass where the system has it.
    @ViewBuilder func modernButtonStyle() -> some View {
        if #available(macOS 26, *) { buttonStyle(.glass) } else { buttonStyle(.bordered) }
    }
}
