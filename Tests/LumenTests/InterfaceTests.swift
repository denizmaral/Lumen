import AppKit
import Testing
@testable import Lumen

@MainActor @Suite struct MenuBarIconTests {
    private let bright = Reading(logLux: LogLux.from(lux: 800), level: 0.4)

    private func amount(_ style: IconStyle, lux: Double, level: Double) -> Double? {
        MenuBarIcon(style: style, status: .following, reading: Reading(logLux: LogLux.from(lux: lux), level: level)).look.amount
    }

    /// The lux values of the recorded room: dark, a lamp, the room light, and daylight.
    @Test(arguments: IconStyle.allCases.filter { $0 != .capsule })
    func anIconFollowsTheRoomWhateverTheScreenDoes(style: IconStyle) {
        let amounts = [10.0, 95, 245, 5000].compactMap { amount(style, lux: $0, level: 0.25) }
        #expect(amounts.first == 0 && amounts.last == 1)
        #expect(amounts == amounts.sorted() && Set(amounts).count == 4)
        #expect(amount(style, lux: 95, level: 0.9) == amount(style, lux: 95, level: 0.1))
    }

    @Test func theCapsuleShowsTheScreenLikeItsNumber() {
        #expect(amount(.capsule, lux: 5000, level: 0.25) == 0.25)
        #expect(amount(.capsule, lux: 10, level: 0.25) == 0.25)
    }

    @Test func theRaysLightUpOneAfterTheOther() {
        func rays(_ amount: Double) -> [Double] { (0..<SunIcon.rayCount).map { SunIcon.lit(ray: $0, amount: amount) } }
        #expect(rays(0) == [0, 0, 0, 0, 0, 0, 0, 0])
        #expect(rays(0.3125) == [1, 1, 0.5, 0, 0, 0, 0, 0])
        #expect(rays(1) == [1, 1, 1, 1, 1, 1, 1, 1])
    }

    /// A quarter of the light reaches the two rays at the top and top right, nothing else.
    @Test func theLitRaysStartAtTheTopAndGoClockwise() throws {
        let pixels = try Pixels(.sun, IconLook(amount: 0.25, isActive: true))
        let isGold = (0..<SunIcon.rayCount).map { index in
            let angle = 2 * Double.pi * Double(index) / Double(SunIcon.rayCount), radius = SunIcon.size.width / 2 - 1.3
            return pixels.color(x: sin(angle) * radius, y: cos(angle) * radius).saturationComponent > 0.5
        }
        #expect(isGold == [true, true, false, false, false, false, false, false])
    }

    /// Every look of every style: something to see, nothing cut off at the edge of the image,
    /// centered from side to side, and different for dark, bright and paused.
    @Test(arguments: IconStyle.allCases)
    func everyStyleIsWholeCenteredAndTellsItsStatesApart(style: IconStyle) throws {
        var seen: Set<Data> = []
        for (amount, isActive) in [(0.0, true), (0.5, true), (1.0, true), (0.5, false), (nil, false)] as [(Double?, Bool)] {
            let pixels = try Pixels(style, IconLook(amount: amount, isActive: isActive))
            let ink = try #require(pixels.inkedColumns)
            #expect(abs(ink.lowerBound + ink.upperBound - (pixels.columns.lowerBound + pixels.columns.upperBound)) <= 1)
            #expect(!pixels.touchesTheEdge)
            seen.insert(pixels.data)
        }
        #expect(seen.count == 5)
    }

    @Test func onlyASteeringLumenIsActive() {
        func isActive(_ status: BrightnessController.Status, _ reading: Reading?) -> Bool {
            MenuBarIcon(style: .sun, status: status, reading: reading).look.isActive
        }
        #expect(isActive(.following, bright))
        #expect(!isActive(.following, nil))
        for status in [BrightnessController.Status.paused, .held(.lidClosed), .off, .unavailable] {
            #expect(!isActive(status, bright))
        }
    }

    @Test func offIsDimmedAndPausedIsNot() {
        #expect(MenuBarIcon(style: .sun, status: .off, reading: nil).isDimmed)
        #expect(!MenuBarIcon(style: .sun, status: .paused, reading: bright).isDimmed)
    }

    /// macOS colors a monochrome icon to suit the menu bar, and must leave the others alone.
    @Test(arguments: IconStyle.allCases)
    func theImageIsReusedAndKeepsItsColors(style: IconStyle) {
        let icon = MenuBarIcon(style: style, status: .following, reading: bright)
        #expect(icon.image.isTemplate == style.drawing.isMonochrome)
        #expect(icon.image === MenuBarIcon(style: style, status: .following, reading: Reading(logLux: 3.5, level: 0.4)).image)
    }

    /// The dot is at the top right and whole, and the icon doesn't move.
    @Test(arguments: IconStyle.allCases)
    func aWaitingUpdateAddsADot(style: IconStyle) throws {
        func image(hasUpdate: Bool) -> NSImage {
            MenuBarIcon(style: style, status: .following, reading: bright, hasUpdate: hasUpdate).image
        }
        let plain = image(hasUpdate: false), badged = image(hasUpdate: true)
        let plainPixels = try Pixels(plain), badgedPixels = try Pixels(badged)
        let center = UpdateBadge.center(on: style.drawing)
        let dot = CGPoint(x: center.x + 2.7, y: center.y)      // beside the arrow
        #expect(badgedPixels.alpha(x: dot.x, y: dot.y) > 0.95 && plainPixels.alpha(x: dot.x, y: dot.y) < 0.5)

        let left = stride(from: -plain.size.width / 2 + 0.25, to: 0, by: 0.5)
        let rows = Array(stride(from: -plain.size.height / 2 + 0.25, to: plain.size.height / 2, by: 0.5))
        #expect(left.allSatisfy { x in
            rows.allSatisfy { y in abs(plainPixels.alpha(x: x, y: y) - badgedPixels.alpha(x: x, y: y)) < 0.02 }
        })

        #expect(badged.isTemplate == plain.isTemplate)
        #expect(badged.size.width >= plain.size.width && badged.size.height >= plain.size.height)
        #expect([plain.size, badged.size].allSatisfy { $0 == $0.wholePoints })   // else it is blurred
        #expect(badged.size.height <= 22)    // what fits into a menu bar
    }

    /// An icon on an empty bitmap with one point of room around its canvas.
    private struct Pixels {
        private let bitmap: NSBitmapImageRep, scale = 4.0
        private let width: Int, height: Int, edge: CGSize
        let data: Data

        init(_ style: IconStyle, _ look: IconLook) throws {
            try self.init(style.drawing.canvas) { style.drawing.draw(look, in: $0, ink: .black) }
        }

        init(_ image: NSImage) throws {
            try self.init(image.size) { context in
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
                image.draw(in: CGRect(x: -image.size.width / 2, y: -image.size.height / 2,
                                      width: image.size.width, height: image.size.height))
                NSGraphicsContext.restoreGraphicsState()
            }
        }

        /// `draw` gets a context in points with the origin in the middle and y up.
        private init(_ canvas: CGSize, draw: (CGContext) -> Void) throws {
            width = Int(((canvas.width + 2) * scale).rounded(.up))
            height = Int(((canvas.height + 2) * scale).rounded(.up))
            edge = canvas
            let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 4 * width,
                                                 space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.translateBy(x: Double(width) / 2, y: Double(height) / 2)
            context.scaleBy(x: scale, y: scale)
            draw(context)
            bitmap = NSBitmapImageRep(cgImage: try #require(context.makeImage()))
            data = Data(bytes: try #require(context.data), count: 4 * width * height)
        }

        private func alpha(_ x: Int, _ y: Int) -> UInt8 { data[data.startIndex + 4 * (y * width + x) + 3] }

        var columns: ClosedRange<Int> { 0...(width - 1) }
        var inkedColumns: ClosedRange<Int>? {
            let inked = columns.filter { x in (0..<height).contains { alpha(x, $0) > 25 } }
            return inked.isEmpty ? nil : inked.first!...inked.last!
        }

        /// Anything outside the canvas would be cut off in the menu bar.
        var touchesTheEdge: Bool {
            (0..<height).contains { y in
                columns.contains { x in
                    let dx = abs(Double(x) + 0.5 - Double(width) / 2), dy = abs(Double(y) + 0.5 - Double(height) / 2)
                    return (dx > edge.width / 2 * scale + 1 || dy > edge.height / 2 * scale + 1) && alpha(x, y) > 12
                }
            }
        }

        /// In points from the middle, y up; bitmap rows run downwards.
        func color(x: Double, y: Double) -> NSColor {
            bitmap.colorAt(x: Int(Double(width) / 2 + x * scale), y: Int(Double(height) / 2 - y * scale)) ?? .clear
        }

        func alpha(x: Double, y: Double) -> CGFloat { color(x: x, y: y).alphaComponent }
    }

    @Test func everyStatusHasItsOwnSentence() {
        let statuses: [BrightnessController.Status] = [
            .unavailable, .off, .paused, .following, .held(.asleep), .held(.locked), .held(.lidClosed),
            .held(.noBuiltin), .held(.settling)]
        #expect(Set(statuses.map(\.sentence)).count == statuses.count)
    }
}

@MainActor @Suite struct MenuBarSettingsTests {
    private let store = FakeSettings()

    @Test func aPreviewShowsAStyleWithoutChoosingIt() {
        let settings = MenuBarSettings(settings: store)
        settings.style = .dial
        settings.preview(.sky)
        #expect(settings.shownStyle == .sky && settings.style == .dial)
        #expect(MenuBarSettings(settings: store).shownStyle == .dial)
        settings.endPreview()
        #expect(settings.shownStyle == .dial)
    }

    /// The pointer can enter the next tile before it leaves the last one.
    @Test func leavingATileKeepsThePreviewOfTheNext() {
        let settings = MenuBarSettings(settings: store)
        settings.preview(.sky)
        settings.preview(.orb)
        settings.endPreview(of: .sky)
        #expect(settings.shownStyle == .orb)
        settings.endPreview(of: .orb)
        #expect(settings.shownStyle == settings.style)
    }

    @Test func choicesAreKeptAndAnUnknownStyleIsTheSun() {
        let settings = MenuBarSettings(settings: store)
        #expect(settings.style == .sun && !settings.showsPercent)
        settings.style = .moon
        settings.showsPercent = true
        let next = MenuBarSettings(settings: store)
        #expect(next.style == .moon && next.showsPercent)
        store.set("lava lamp", forKey: "lumen.iconStyle")
        #expect(MenuBarSettings(settings: store).style == .sun)
    }
}

@MainActor @Suite struct DeferredInstallTests {
    let scheduler = VirtualScheduler()

    @Test func anUpdateGoesInAtOnceWhenNobodyNotices() {
        var installs = 0
        DeferredInstall(scheduler: scheduler) { true }.offer(version: "2.0") { installs += 1 }
        #expect(installs == 1)
    }

    @Test func anUpdateWaitsForAQuietMomentAndGoesInOnce() {
        var installs = 0, isQuiet = false
        let update = DeferredInstall(scheduler: scheduler) { isQuiet }
        update.offer(version: "2.0") { installs += 1 }
        scheduler.run(for: 600)
        #expect(installs == 0 && update.version == "2.0")
        isQuiet = true
        scheduler.run(for: 60)
        #expect(installs == 1 && update.version == nil)
        scheduler.run(for: 600)
        #expect(installs == 1)
    }

    @Test func theUserCanInstallWithoutWaiting() {
        var installs = 0
        let update = DeferredInstall(scheduler: scheduler) { false }
        update.offer(version: "2.0") { installs += 1 }
        update.installNow()
        scheduler.run(for: 600)
        #expect(installs == 1)
    }
}
