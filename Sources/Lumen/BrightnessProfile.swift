import Foundation

/// A named brightness behavior: the perceptual lux→brightness curve plus the
/// two dynamics knobs the controller uses — how fast the *estimate* of ambient
/// light tracks (`processStd`), and how gently the *screen* eases to it
/// (`displayTau`). See `BrightnessController` for how they're applied.
struct BrightnessProfile: Identifiable, Equatable {
    let id: String
    let name: String
    let subtitle: String
    let symbol: String          // SF Symbol name

    let floor: Double           // minimum brightness in pitch dark (0...1)
    let ceiling: Double         // maximum brightness in bright light (0...1)
    let gamma: Double           // curve shape; >1 rises slower, <1 rises faster
    let luxAtCeiling: Double    // ambient lux that reaches `ceiling`

    // Dynamics:
    let processStd: Double      // Kalman process noise, in log10-lux per tick — how
                                // much we believe true ambient can move each step.
                                // Higher tracks faster; lower is steadier.
    let displayTau: Double      // critically-damped settle time (seconds) of the
                                // screen glide. Higher = slower, gentler easing.

    /// Brightness (0...1) for an ambient level on the `LogLux` scale: the curve plus
    /// the user's `lift`.
    func level(forLogLux logLux: Double, lift: Double) -> Double {
        let position = min(1, max(0, logLux / LogLux.from(lux: luxAtCeiling)))
        let curve = floor + (ceiling - floor) * pow(position, gamma)
        return min(1, max(0, curve + lift))
    }

    /// Generic all-day curve: tracks ambient light like macOS auto-brightness
    /// (comfortable floor, perceptual mapping, full range in bright light) but
    /// reacts fast instead of getting stuck. Its floor sits above Coder's.
    static let adaptive = BrightnessProfile(
        id: "adaptive",
        name: "Adaptive",
        subtitle: "All-day default — steady, never stuck",
        symbol: "sun.max",
        floor: 0.18, ceiling: 1.0, gamma: 0.90, luxAtCeiling: 2200,
        processStd: 0.05, displayTau: 0.6
    )

    /// Softer band, tuned for sensitive eyes: a slow estimate and a very smooth
    /// glide, so brightness eases continuously and imperceptibly.
    static let sensitiveEyes = BrightnessProfile(
        id: "sensitive",
        name: "Sensitive Eyes",
        subtitle: "Soft range, imperceptible ease",
        symbol: "eye",
        floor: 0.18, ceiling: 0.72, gamma: 0.85, luxAtCeiling: 1500,
        processStd: 0.012, displayTau: 3.0
    )

    /// Dim, narrow, and very stable — minimizes distracting shifts while you work.
    static let coder = BrightnessProfile(
        id: "coder",
        name: "Coder / Focus",
        subtitle: "Dim & stable, low distraction",
        symbol: "chevron.left.forwardslash.chevron.right",
        floor: 0.12, ceiling: 0.58, gamma: 1.10, luxAtCeiling: 1800,
        processStd: 0.018, displayTau: 1.2
    )

    static let allProfiles: [BrightnessProfile] = [adaptive, sensitiveEyes, coder]
}
