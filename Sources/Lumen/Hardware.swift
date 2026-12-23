import CoreGraphics
import Foundation

// What the control loop needs from the machine. The app passes the real sensor, displays
// and settings; tests pass fakes, so no test ever touches a display or the disk.

@MainActor
protocol LightSensing {
    /// Ambient light in lux, or nil if the sensor produced no reading.
    func read() -> Double?
}

@MainActor
protocol PanelControlling {
    var isAvailable: Bool { get }
    /// The built-in display, or nil while it's inactive.
    var activeID: CGDirectDisplayID? { get }
    func get(_ display: CGDirectDisplayID) -> Double?
    @discardableResult func set(_ value: Double, display: CGDirectDisplayID) -> Bool
}

@MainActor
protocol ExternalMirroring {
    /// Names of the connected external screens, whether or not they accept writes.
    var screenNames: [String] { get }
    /// A monitor that was found doesn't take writes; it is left alone until `resolve()`.
    var hasGivenUp: Bool { get }
    /// Finds the monitors to write to. Until the first call there are none.
    func resolve()
    /// Stops all writes until the next `resolve()`.
    func suspend()
    func setBrightness(_ value: Double)
}

@MainActor
protocol DisplayHolding: AnyObject {
    var onChange: (() -> Void)? { get set }
    func currentHold() -> DisplayGuard.Hold?
    func reconcile()
}

/// Where the user's settings are kept.
protocol SettingsStore: AnyObject {
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
}

extension UserDefaults: SettingsStore {}
extension AmbientLightSensor: LightSensing {}
extension DisplayBrightness: PanelControlling {}
extension ExternalDisplay: ExternalMirroring {}
extension DisplayGuard: DisplayHolding {}
