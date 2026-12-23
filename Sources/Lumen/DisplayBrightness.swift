import Foundation
import CoreGraphics

// MARK: - Private DisplayServices symbols
//
// The built-in display's brightness is controlled via DisplayServices, a
// private framework (the same path menu-bar brightness apps use). Loaded with
// dlopen so there is no link-time dependency on a private framework.
// Proven working on M5 Pro / macOS 26.5 (get + set both succeed).

/// Reads and sets the built-in display brightness (0...1).
final class DisplayBrightness {
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32

    private let setFn: SetFn?
    private let getFn: GetFn?

    init() {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        if let handle = dlopen(path, RTLD_NOW) {
            setFn = dlsym(handle, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: SetFn.self) }
            getFn = dlsym(handle, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: GetFn.self) }
        } else {
            setFn = nil
            getFn = nil
        }
    }

    var isAvailable: Bool { setFn != nil && getFn != nil }
    var activeID: CGDirectDisplayID? { Self.builtinDisplayID }

    /// The built-in display, or nil while it's inactive (lid closed, for one).
    /// DisplayServices only drives Apple/built-in panels, so there is deliberately
    /// no fallback to "main": that can be an external monitor.
    static var builtinDisplayID: CGDirectDisplayID? {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        guard count > 0 else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        return ids.first { CGDisplayIsBuiltin($0) != 0 }
    }

    /// Current brightness in 0...1, or nil on failure.
    func get(_ display: CGDirectDisplayID) -> Double? {
        guard let getFn else { return nil }
        var value: Float = 0
        return getFn(display, &value) == 0 ? Double(value) : nil
    }

    /// Sets brightness (clamped to 0...1). Returns true on success.
    @discardableResult
    func set(_ value: Double, display: CGDirectDisplayID) -> Bool {
        guard let setFn else { return false }
        let clamped = Float(min(1, max(0, value)))
        return setFn(display, clamped) == 0
    }
}
