import Foundation
import IOKit

// MARK: - Private IOKit HID symbols
//
// Apple removed the public ambient-light-sensor API on Apple Silicon, but the
// sensor is still reachable through IOHIDEventSystemClient. These symbols are
// exported from IOKit.framework — undocumented but stable across recent macOS.
// Proven working on M5 Pro / macOS 26.5 (returns live lux).

private typealias ClientRef = UnsafeMutableRawPointer
private typealias ServiceRef = UnsafeMutableRawPointer
private typealias EventRef = UnsafeMutableRawPointer

@_silgen_name("IOHIDEventSystemClientCreate")
private func IOHIDEventSystemClientCreate(_ allocator: CFAllocator?) -> ClientRef?

@_silgen_name("IOHIDEventSystemClientSetMatching")
private func IOHIDEventSystemClientSetMatching(_ client: ClientRef?, _ matching: CFDictionary?) -> Int32

@_silgen_name("IOHIDEventSystemClientCopyServices")
private func IOHIDEventSystemClientCopyServices(_ client: ClientRef?) -> CFArray?

@_silgen_name("IOHIDServiceClientCopyEvent")
private func IOHIDServiceClientCopyEvent(_ service: ServiceRef?, _ type: Int64, _ options: Int32, _ timestamp: Int64) -> EventRef?

@_silgen_name("IOHIDEventGetFloatValue")
private func IOHIDEventGetFloatValue(_ event: EventRef?, _ field: Int32) -> Double

/// Reads the built-in ambient light sensor in lux.
final class AmbientLightSensor {
    private let client: ClientRef
    private let services: [AnyObject]

    // kIOHIDEventTypeAmbientLightSensor = 12; field = (type << 16) | 0.
    private let alsEventType: Int64 = 12
    private let alsLevelField: Int32 = Int32(12 << 16)

    init?() {
        guard let c = IOHIDEventSystemClientCreate(kCFAllocatorDefault) else { return nil }
        // Match the Apple ambient light sensor service (AppleVendor usage page).
        let matching: [String: Any] = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 4]
        _ = IOHIDEventSystemClientSetMatching(c, matching as CFDictionary)
        guard let svcs = IOHIDEventSystemClientCopyServices(c) as? [AnyObject], !svcs.isEmpty else {
            return nil
        }
        client = c
        services = svcs
    }

    /// Returns the latest lux reading, or nil if the sensor produced no event.
    func read() -> Double? {
        for svc in services {
            let ptr = Unmanaged.passUnretained(svc).toOpaque()
            guard let event = IOHIDServiceClientCopyEvent(ptr, alsEventType, 0, 0) else { continue }
            let lux = IOHIDEventGetFloatValue(event, alsLevelField)
            // IOHIDServiceClientCopyEvent returns a +1 reference — balance it.
            Unmanaged<AnyObject>.fromOpaque(event).release()
            if lux >= 0 { return lux }
        }
        return nil
    }
}
