import AppKit
import IOKit

// MARK: - Private IOAVService (DDC/CI over I2C) symbols
//
// Third-party monitors don't respond to DisplayServices; their brightness is
// set over DDC/CI (I2C, VCP feature 0x10). On Apple Silicon that path runs
// through IOAVService — the same private API MonitorControl / m1ddc use.
// Verified writing to the attached display on M5 Pro / macOS 26.

private typealias IOAVServiceRef = CFTypeRef

@_silgen_name("IOAVServiceCreateWithService")
private func IOAVServiceCreateWithService(_ allocator: CFAllocator?, _ service: io_service_t) -> IOAVServiceRef?

@_silgen_name("IOAVServiceWriteI2C")
private func IOAVServiceWriteI2C(_ service: IOAVServiceRef, _ chip: UInt32, _ offset: UInt32,
                                 _ input: UnsafeMutableRawPointer, _ size: UInt32) -> kern_return_t

/// Mirrors brightness to the external monitor(s) over DDC/CI.
///
/// Write-only: DDC reads are slow and unreliable on many monitors, so there's no
/// manual-override detection on externals: Lumen just pushes its computed level
/// to every external it finds. An I2C transaction can block for tens of ms, so each
/// monitor has its own background queue and `CoalescingWriter`; a slow or failing
/// monitor holds up neither the UI nor another monitor.
@MainActor
final class ExternalDisplay {
    private var writers: [CoalescingWriter] = []

    private nonisolated static let brightnessVCP: UInt8 = 0x10
    private static let writeSpacing: TimeInterval = 0.015   // a moment for the monitor between writes
    /// A transaction takes tens of ms, so retrying twice a second leaves the bus idle
    /// more than nine tenths of the time.
    private static let retryInterval: TimeInterval = 0.5
    /// A monitor may refuse writes while its link settles; one that still refuses after
    /// that doesn't take them. The + 1 puts the last attempt at the end of that time.
    private static let maxFailures = Int(DisplayGuard.settle / retryInterval) + 1

    /// A monitor that was found has stopped taking writes, or never took any.
    var hasGivenUp: Bool { writers.contains { $0.hasGivenUp } }

    /// Names of connected external (non-built-in) displays, e.g. "BenQ RD280UG".
    var screenNames: [String] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                  CGDisplayIsBuiltin(number) == 0 else { return nil }
            return screen.localizedName
        }
    }

    /// (Re)locate the external monitors. Their old handles may not have survived a
    /// sleep or a replug, and what they show is unknown, so everything starts over.
    func resolve() {
        suspend()
        writers = Self.externalAVServices().map { service in
            CoalescingWriter(queue: DispatchQueue(label: "com.denizmaral.Lumen.ddc", qos: .utility),
                             spacing: Self.writeSpacing, retryInterval: Self.retryInterval,
                             maxFailures: Self.maxFailures) { percent in
                Self.setVCP(service, vcp: Self.brightnessVCP, value: UInt16(percent)) == KERN_SUCCESS
            }
        }
    }

    /// Stop all DDC traffic until the next `resolve()`.
    func suspend() {
        writers.forEach { $0.stop() }
        writers = []
    }

    /// Mirror a 0…1 brightness to every external (VCP 0x10 expects 0…100).
    func setBrightness(_ value: Double) {
        let percent = max(0, min(100, Int((value * 100).rounded())))
        writers.forEach { $0.request(percent) }
    }

    // MARK: - Private

    /// DDC/CI "set VCP feature" packet (per the spec / m1ddc), written via I2C.
    private nonisolated static func setVCP(_ service: IOAVServiceRef, vcp: UInt8, value: UInt16) -> kern_return_t {
        var data = [UInt8](repeating: 0, count: 6)
        data[0] = 0x84                   // length: 0x80 | 4 data bytes
        data[1] = 0x03                   // "set VCP feature" opcode
        data[2] = vcp
        data[3] = UInt8(value >> 8)
        data[4] = UInt8(value & 0xFF)
        data[5] = 0x6e ^ 0x51 ^ data[0] ^ data[1] ^ data[2] ^ data[3] ^ data[4]   // checksum
        return IOAVServiceWriteI2C(service, 0x37, 0x51, &data, 6)
    }

    /// Every external display's DCPAVServiceProxy → IOAVService.
    private static func externalAVServices() -> [IOAVServiceRef] {
        var result: [IOAVServiceRef] = []
        var iter = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault,
                                           IOServiceMatching("DCPAVServiceProxy"), &iter) == KERN_SUCCESS
        else { return result }
        defer { IOObjectRelease(iter) }

        var svc = IOIteratorNext(iter)
        while svc != 0 {
            let location = IORegistryEntryCreateCFProperty(svc, "Location" as CFString,
                                                           kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            if location == "External", let av = IOAVServiceCreateWithService(kCFAllocatorDefault, svc) {
                result.append(av)
            }
            IOObjectRelease(svc)
            svc = IOIteratorNext(iter)
        }
        return result
    }
}
