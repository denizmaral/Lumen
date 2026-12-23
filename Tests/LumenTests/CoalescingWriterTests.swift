import Foundation
import Testing
@testable import Lumen

/// A device whose writes the test lets through one at a time.
private final class GatedDevice: @unchecked Sendable {
    static let maxFailures = 10
    let started = DispatchSemaphore(value: 0)
    let gate = DispatchSemaphore(value: 0)
    let queue = DispatchQueue(label: "test.device")
    private let lock = NSLock()
    private var log: [Int] = []
    private let accepts: @Sendable (Int) -> Bool

    init(accepts: @escaping @Sendable (Int) -> Bool = { _ in true }) { self.accepts = accepts }

    var attempts: [Int] { lock.withLock { log } }

    func makeWriter() -> CoalescingWriter {
        CoalescingWriter(queue: queue, spacing: 0, retryInterval: 0, maxFailures: Self.maxFailures) { value in
            self.started.signal()
            self.gate.wait()
            self.lock.withLock { self.log.append(value) }
            return self.accepts(value)
        }
    }

    /// Lets every write through and waits until the queue is empty.
    func finish() {
        for _ in 0..<100 { gate.signal() }
        queue.sync {}
    }
}

@Suite struct CoalescingWriterTests {
    @Test func valuesRequestedDuringAWriteCollapseToTheLatest() {
        let device = GatedDevice()
        let writer = device.makeWriter()
        writer.request(1)
        device.started.wait()                    // the write of 1 is under way
        for value in 2...60 { writer.request(value) }
        device.finish()
        #expect(device.attempts == [1, 60])
    }

    @Test func anUnchangedValueIsNotWrittenAgain() {
        let device = GatedDevice()
        let writer = device.makeWriter()
        writer.request(40)
        device.finish()
        writer.request(40)
        device.finish()
        #expect(device.attempts == [40])
    }

    @Test func aShortFailureIsRetriedUntilTheValueIsWritten() {
        let remaining = Counter(3)
        let device = GatedDevice { _ in !remaining.takeOne() }
        let writer = device.makeWriter()
        writer.request(40)
        device.finish()
        #expect(device.attempts == [40, 40, 40, 40])
        #expect(!writer.hasGivenUp)
    }

    @Test func aDeviceThatRefusesEveryWriteIsLeftAloneEvenWhenTheValueChanges() {
        let device = GatedDevice { _ in false }
        let writer = device.makeWriter()
        for value in 1...20 {
            writer.request(value)
            device.finish()
        }
        #expect(device.attempts.count == GatedDevice.maxFailures)
        #expect(writer.hasGivenUp)
    }

    @Test func aFailingDeviceDoesNotAffectAnother() {
        let bad = GatedDevice { _ in false }, good = GatedDevice()
        let writers = [bad.makeWriter(), good.makeWriter()]
        for value in [10, 20, 30, 40, 50] {
            writers.forEach { $0.request(value) }
            bad.finish()
            good.finish()
        }
        #expect(good.attempts == [10, 20, 30, 40, 50])
    }

    @Test func nothingIsWrittenAfterStop() {
        let device = GatedDevice()
        let writer = device.makeWriter()
        writer.request(1)
        device.started.wait()
        writer.request(2)
        writer.stop()
        device.finish()
        writer.request(3)
        device.finish()
        #expect(device.attempts == [1])
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var left: Int
    init(_ count: Int) { left = count }
    func takeOne() -> Bool { lock.withLock { left -= 1; return left >= 0 } }
}
