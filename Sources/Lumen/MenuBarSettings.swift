import Observation

/// What the user chose for the menu bar, and what they are trying out.
@MainActor
@Observable
final class MenuBarSettings {
    var style: IconStyle { didSet { settings.set(style.rawValue, forKey: Keys.style) } }

    /// Whether the screen brightness stands next to the icon, as a number.
    var showsPercent: Bool { didSet { settings.set(showsPercent, forKey: Keys.showsPercent) } }

    /// The style under the pointer in the picker. The menu bar shows it until the pointer
    /// leaves. Never saved.
    private(set) var previewed: IconStyle?

    var shownStyle: IconStyle { previewed ?? style }

    @ObservationIgnored private let settings: SettingsStore

    private enum Keys {
        static let style = "lumen.iconStyle"
        static let showsPercent = "lumen.showsPercent"
    }

    init(settings: SettingsStore) {
        self.settings = settings
        style = (settings.object(forKey: Keys.style) as? String).flatMap(IconStyle.init) ?? .sun
        showsPercent = settings.object(forKey: Keys.showsPercent) as? Bool ?? false
    }

    func preview(_ style: IconStyle) { previewed = style }

    /// The pointer left `style`. It may have reached the next one already, which stays.
    func endPreview(of style: IconStyle) {
        if previewed == style { previewed = nil }
    }

    func endPreview() { previewed = nil }
}
