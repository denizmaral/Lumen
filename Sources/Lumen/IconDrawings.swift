import AppKit

// The menu-bar styles. Sizes are in points of the menu bar; see `IconDrawing`.

/// A pie chart made of rays: they light up one after the other, clockwise from the top. All
/// rays have the same size, so the sun is always centered.
enum SunIcon: IconDrawing {
    static let rayCount = SmallSun.rays.count
    static let size = SmallSun.size
    static let margin: CGFloat = 3.9         // makes 22 points, the height of a menu-bar icon

    private static let gold = NSColor(srgbRed: 1, green: 0.70, blue: 0.16, alpha: 1)
    private static let strongestGlow = 0.5

    /// How far a ray is lit, 0...1. Ray 0 is at the top, the others follow clockwise.
    static func lit(ray index: Int, amount: Double) -> Double {
        min(1, max(0, amount * Double(rayCount) - Double(index)))
    }

    static func draw(_ look: IconLook, in context: CGContext, ink: NSColor) {
        let amount = look.amount ?? 0
        func color(ray index: Int) -> NSColor { .unlit.mixed(with: gold, lit(ray: index, amount: amount)) }
        if look.isActive {                   // with the square, so only a bright room really glows
            context.fillGlow(gold, opacity: strongestGlow * amount * amount, radius: SmallSun.rays.reach + margin)
        }
        context.fillCore(radius: SmallSun.core, color(ray: 0), isHollow: !look.isActive)
        for index in 0..<rayCount { SmallSun.rays.fill(index, color(ray: index), in: context) }
    }
}

/// A window on a little sky: night with moon and stars, dawn, and a day with a high sun.
enum SkyIcon: IconDrawing {
    static let size = CGSize(width: 30, height: 15)

    private static let zenith = ColorRamp([(0, 0x070B26), (0.25, 0x1D1E5C), (0.45, 0x4C4AA8), (0.7, 0x3F8FEA), (1, 0x1E8BFF)])
    private static let horizon = ColorRamp([(0, 0x1C2358), (0.25, 0x8A3F86), (0.45, 0xFF8A4C), (0.7, 0xFFD08A), (1, 0x8FD6FF)])
    private static let sun = ColorRamp([(0.15, 0xFF6A3C), (0.45, 0xFFB04A), (0.8, 0xFFE27A), (1, 0xFFF6C8)])
    private static let moonlight = NSColor(srgbRed: 1, green: 0.95, blue: 0.81, alpha: 1)
    private static let stars: [(x: CGFloat, y: CGFloat, radius: CGFloat)] =
        [(-9, 3, 0.6), (-3.5, -2, 0.45), (0.5, 4, 0.5), (-11, -3, 0.4), (11.5, -3.5, 0.45)]

    static func draw(_ look: IconLook, in context: CGContext, ink: NSColor) {
        let amount = look.amount ?? 0, night = 1 - smooth(0.12, 0.38, amount), day = smooth(0.12, 1, amount)
        func tone(_ color: NSColor) -> NSColor { look.isActive ? color : color.withoutColor }
        let frame = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
        let window = CGPath(roundedRect: frame, cornerWidth: size.height / 2, cornerHeight: size.height / 2, transform: nil)

        context.saveGState()
        context.addPath(window)
        context.clip()
        context.fillGradient(from: tone(horizon.color(at: amount)), at: CGPoint(x: 0, y: frame.minY),
                             to: tone(zenith.color(at: amount)), at: CGPoint(x: 0, y: frame.maxY))
        for star in stars {
            context.fillCircle(at: CGPoint(x: star.x, y: star.y), radius: star.radius, .white.withAlphaComponent(night))
        }
        if night > 0 {
            let moon = CGPoint(x: 6.5, y: 0.8 + 3 * (1 - night)), radius: CGFloat = 4
            context.addPath(.circle(at: moon, radius: radius)
                .subtracting(.circle(at: CGPoint(x: moon.x + 2.1, y: moon.y + 1.3), radius: 3.7)))
            context.setFillColor(tone(moonlight).withAlphaComponent(night).cgColor)
            context.fillPath()
        }
        if day > 0 {
            let position = CGPoint(x: -8 + 8 * day, y: -11.5 + 13 * pow(day, 0.75)), color = tone(sun.color(at: amount))
            context.fillGlow(color, opacity: 0.75, at: position, radius: 7 + 6 * amount)
            context.fillCircle(at: position, radius: 3.5, color)
        }
        context.restoreGState()

        context.addPath(window.copy(strokingWithWidth: 0.6, lineCap: .butt, lineJoin: .round, miterLimit: 1).intersection(window))
        context.setFillColor(NSColor.unlit.withAlphaComponent(0.6).cgColor)
        context.fillPath()
    }
}

/// The sun climbs over the horizon.
enum SunriseIcon: IconDrawing {
    static let size = CGSize(width: 20, height: 16)
    static let isMonochrome = true

    private static let core: CGFloat = 3.3
    private static let rays = Rays(count: 8, from: core + 1.2, length: 1.9, width: 1.3)
    private static let lineWidth: CGFloat = 1.4
    private static let line = -size.height / 2 + lineWidth / 2
    private static let ground = line + lineWidth / 2 + 0.7        // nothing of the sun shows below
    /// From a sun just peeping over the horizon to a whole one above it.
    private static let climb = (ground - 1.6)...(ground + rays.reach)

    static func draw(_ look: IconLook, in context: CGContext, ink: NSColor) {
        let height = climb.lowerBound + (climb.upperBound - climb.lowerBound) * (look.amount ?? 0)
        context.saveGState()
        context.clip(to: CGRect(x: -size.width / 2, y: ground, width: size.width, height: size.height))
        context.translateBy(x: 0, y: height)
        context.fillCore(radius: core, ink, isHollow: !look.isActive)
        // A ray appears once all of it is over the horizon; half of one looks like dirt.
        for index in 0..<rays.count where height + rays.lowestPoint(index) >= ground - 0.01 {
            rays.fill(index, ink, in: context)
        }
        context.restoreGState()
        context.addPath(CGPath(roundedRect: CGRect(x: -size.width / 2, y: line - lineWidth / 2, width: size.width, height: lineWidth),
                               cornerWidth: lineWidth / 2, cornerHeight: lineWidth / 2, transform: nil))
        context.setFillColor(ink.cgColor)
        context.fillPath()
    }
}

/// A glass ball that warms up from night blue to gold and starts to glow.
enum OrbIcon: IconDrawing {
    static let size = CGSize(width: 2 * radius, height: 2 * radius)
    static let margin: CGFloat = 4.5

    private static let radius: CGFloat = 6.5
    private static let inside = ColorRamp([(0, 0x4B4FB8), (0.25, 0xB0489A), (0.45, 0xFF7A3D), (0.7, 0xFFB62E), (1, 0xFFF0A8)])
    private static let rim = ColorRamp([(0, 0x2A2F7A), (0.25, 0x5A2A86), (0.45, 0xB62A4E), (0.7, 0xF07A1A), (1, 0xFFB92E)])

    static func draw(_ look: IconLook, in context: CGContext, ink: NSColor) {
        let amount = look.amount ?? 0
        func tone(_ ramp: ColorRamp) -> NSColor { look.isActive ? ramp.color(at: amount) : ramp.color(at: amount).withoutColor }
        if look.isActive { context.fillGlow(tone(inside), opacity: 0.7 * amount, radius: radius + margin) }
        context.saveGState()
        context.addPath(.circle(at: .zero, radius: radius))
        context.clip()
        context.fillGradient(from: tone(inside), to: tone(rim), center: CGPoint(x: 0, y: -2.2), radius: radius * 1.35)
        context.fillGlow(.white, opacity: 0.8, at: CGPoint(x: -1.9, y: 2.8), radius: 3.4)
        context.restoreGState()
    }
}

/// The moon waxes from a crescent to a full one, then turns into the sun.
enum MoonIcon: IconDrawing {
    static let size = SmallSun.size
    static let isMonochrome = true

    private static let moon: CGFloat = 5.8                        // radius
    private static let shadow = 0.28                              // opacity of the moon's dark side
    private static let fullMoon = 0.45, sunrise = 0.5...1.0       // amounts
    private static let tilt = 0.4                                 // of the terminator, in radians

    static func draw(_ look: IconLook, in context: CGContext, ink: NSColor) {
        let amount = look.amount ?? 0, day = smooth(sunrise.lowerBound, sunrise.upperBound, amount)
        let radius = moon + (SmallSun.core - moon) * day
        if look.isActive {
            context.fillCircle(at: .zero, radius: radius, ink.withAlphaComponent(shadow))
        } else {
            context.fillCore(radius: radius, ink, isHollow: true)
        }
        context.addPath(litSide(radius: radius, lit: 0.2 + 0.8 * min(1, amount / fullMoon)))
        context.setFillColor(ink.withAlphaComponent(look.isActive ? 1 : shadow).cgColor)
        context.fillPath()
        guard day > 0 else { return }
        for index in 0..<SmallSun.rays.count { SmallSun.rays.fill(index, ink.withAlphaComponent(day), in: context) }
    }

    /// The lit half, less or more the half ellipse up to the line between light and dark.
    private static func litSide(radius: CGFloat, lit: Double) -> CGPath {
        let half = CGMutablePath(), width = radius * abs(2 * lit - 1)
        half.addArc(center: .zero, radius: radius, startAngle: .pi / 2, endAngle: 1.5 * .pi, clockwise: false)
        half.closeSubpath()
        let ellipse = CGPath(ellipseIn: CGRect(x: -width, y: -radius, width: 2 * width, height: 2 * radius), transform: nil)
        var turn = CGAffineTransform(rotationAngle: tilt)
        let shape = lit >= 1 ? .circle(at: .zero, radius: radius) : lit < 0.5 ? half.subtracting(ellipse) : half.union(ellipse)
        return shape.copy(using: &turn) ?? shape
    }
}

/// A ring that fills up.
enum DialIcon: IconDrawing {
    static let size = CGSize(width: 16, height: 16)
    static let isMonochrome = true

    private static let lineWidth: CGFloat = 2, core: CGFloat = 2.7
    private static let radius = (size.width - lineWidth) / 2
    private static let start = 1.25 * CGFloat.pi, sweep = 1.5 * CGFloat.pi     // open at the bottom
    private static let empty = 0.3                                // opacity

    static func draw(_ look: IconLook, in context: CGContext, ink: NSColor) {
        func ring(_ part: Double, _ color: NSColor) {
            context.setLineWidth(lineWidth)
            context.setLineCap(.round)
            context.setStrokeColor(color.cgColor)
            context.addArc(center: .zero, radius: radius, startAngle: start, endAngle: start - sweep * part, clockwise: true)
            context.strokePath()
        }
        ring(1, ink.withAlphaComponent(empty))
        if let amount = look.amount, amount > 0 { ring(amount, ink) }
        context.fillCore(radius: core, ink, isHollow: !look.isActive)
    }
}

/// The screen brightness as a number in a capsule that fills up with it. The only style
/// that shows the screen instead of the room, because that is what the number says.
enum CapsuleIcon: IconDrawing {
    static let size = CGSize(width: 32, height: 14)
    static let isMonochrome = true
    static let showsPercent = true
    static let steps = 100

    private static let empty = 0.3                                // opacity
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .bold)

    static func amount(for reading: Reading) -> Double { reading.level }

    static func draw(_ look: IconLook, in context: CGContext, ink: NSColor) {
        let frame = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
        let capsule = CGPath(roundedRect: frame, cornerWidth: size.height / 2, cornerHeight: size.height / 2, transform: nil)
        context.addPath(capsule)
        context.setFillColor(ink.withAlphaComponent(empty).cgColor)
        context.fillPath()

        let text = look.amount.map { "\(Int(($0 * 100).rounded()))" } ?? "–"
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            .font: font, .foregroundColor: ink]))
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: -width / 2, y: -font.capHeight / 2)
        CTLineDraw(line, context)
        if look.isActive, let amount = look.amount {
            context.addPath(capsule)
            context.clip()
            context.setBlendMode(.xor)       // the digits are cut out where the fill covers them
            context.setFillColor(ink.cgColor)
            context.fill(CGRect(x: frame.minX, y: frame.minY, width: frame.width * amount, height: frame.height))
        }
        context.endTransparencyLayer()
    }
}

// MARK: - Update badge

/// Tells that a new version is waiting: a dot with a down arrow at the top right of an
/// icon, with a gap around it so it stands out on any style. Red like the badges of macOS,
/// or in the ink of a monochrome icon, where the arrow is cut out.
enum UpdateBadge {
    private static let radius: CGFloat = 3.8
    private static let gap: CGFloat = 1
    private static let arrow = (length: CGFloat(4.2), head: CGFloat(1.6), lineWidth: CGFloat(1.1))

    static func center(on drawing: any IconDrawing.Type) -> CGPoint {
        CGPoint(x: drawing.size.width / 2 - 0.6, y: drawing.size.height / 2 - 1.4)
    }

    /// Room for icon and badge. Grows on both sides, so the icon stays in the middle.
    static func canvas(for drawing: any IconDrawing.Type) -> CGSize {
        let center = center(on: drawing)
        return CGSize(width: max(drawing.canvas.width, 2 * (center.x + radius)),
                      height: max(drawing.canvas.height, 2 * (center.y + radius))).wholePoints
    }

    /// Draws over an icon in the same transparency layer.
    static func draw(on drawing: any IconDrawing.Type, in context: CGContext, ink: NSColor) {
        let center = center(on: drawing)
        context.saveGState()
        context.setBlendMode(.clear)
        context.fillCircle(at: center, radius: radius + gap, ink)
        context.restoreGState()
        context.fillCircle(at: center, radius: radius, drawing.isMonochrome ? ink : .systemRed)

        context.saveGState()
        context.translateBy(x: center.x, y: center.y - arrow.length / 2)     // the tip
        context.move(to: CGPoint(x: 0, y: arrow.length))
        context.addLine(to: .zero)
        context.move(to: CGPoint(x: -arrow.head, y: arrow.head))
        context.addLine(to: .zero)
        context.addLine(to: CGPoint(x: arrow.head, y: arrow.head))
        context.setLineWidth(arrow.lineWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setStrokeColor(NSColor.white.cgColor)
        if drawing.isMonochrome { context.setBlendMode(.clear) }
        context.strokePath()
        context.restoreGState()
    }
}

// MARK: - Shared parts

/// A sun with the proportions of Apple's `sun.max.fill` at the size of a menu-bar icon.
private enum SmallSun {
    static let core: CGFloat = 3.3           // radius
    static let rays = Rays(count: 8, from: core + 1.15, length: 2.6, width: 1.3)
    static let size = CGSize(width: 2 * rays.reach, height: 2 * rays.reach)
}

/// Rays around the origin, the first one at the top and the others clockwise.
private struct Rays {
    let count: Int
    let from: CGFloat                        // distance of the inner end from the middle
    let length: CGFloat
    let width: CGFloat

    var reach: CGFloat { from + length }

    func fill(_ index: Int, _ color: NSColor, in context: CGContext) {
        context.saveGState()
        context.rotate(by: -angle(index))
        context.addPath(CGPath(roundedRect: CGRect(x: -width / 2, y: from, width: width, height: length),
                               cornerWidth: width / 2, cornerHeight: width / 2, transform: nil))
        context.setFillColor(color.cgColor)
        context.fillPath()
        context.restoreGState()
    }

    /// The lowest point of a ray, measured from the middle of the sun.
    func lowestPoint(_ index: Int) -> CGFloat {
        let up = cos(angle(index)), inset = width / 2
        return min((from + inset) * up, (reach - inset) * up) - inset
    }

    private func angle(_ index: Int) -> CGFloat { 2 * .pi * CGFloat(index) / CGFloat(count) }
}

/// Colors at amounts from 0 to 1, mixed in between.
private struct ColorRamp {
    private let stops: [(at: Double, color: NSColor)]

    init(_ stops: [(at: Double, rgb: Int)]) {
        self.stops = stops.map { stop in
            func part(_ shift: Int) -> CGFloat { CGFloat(stop.rgb >> shift & 0xFF) / 0xFF }
            return (stop.at, NSColor(srgbRed: part(16), green: part(8), blue: part(0), alpha: 1))
        }
    }

    func color(at amount: Double) -> NSColor {
        guard let next = stops.firstIndex(where: { $0.at >= amount }) else { return stops[stops.count - 1].color }
        guard next > 0 else { return stops[0].color }
        let from = stops[next - 1], to = stops[next]
        return from.color.mixed(with: to.color, (amount - from.at) / (to.at - from.at))
    }
}

/// 0 up to `start`, 1 from `end` on, and an S-curve in between.
private func smooth(_ start: Double, _ end: Double, _ value: Double) -> Double {
    let part = min(1, max(0, (value - start) / (end - start)))
    return part * part * (3 - 2 * part)
}

private extension NSColor {
    /// Readable on a light and on a dark menu bar.
    static let unlit = NSColor(srgbRed: 0.56, green: 0.56, blue: 0.58, alpha: 1)

    func mixed(with other: NSColor, _ part: Double) -> NSColor { blended(withFraction: part, of: other) ?? other }
    var withoutColor: NSColor {
        let luminance = 0.2126 * redComponent + 0.7152 * greenComponent + 0.0722 * blueComponent
        return NSColor(srgbRed: luminance, green: luminance, blue: luminance, alpha: alphaComponent)
    }
}

private extension CGPath {
    static func circle(at center: CGPoint, radius: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius), transform: nil)
    }
}

private extension CGContext {
    func fillCircle(at center: CGPoint, radius: CGFloat, _ color: NSColor) {
        addPath(.circle(at: center, radius: radius))
        setFillColor(color.cgColor)
        fillPath()
    }

    /// The middle of a sun, a moon or a dial; a ring when Lumen isn't steering the screen.
    func fillCore(radius: CGFloat, _ color: NSColor, isHollow: Bool) {
        guard isHollow else { return fillCircle(at: .zero, radius: radius, color) }
        let line: CGFloat = 1.3
        addPath(.circle(at: .zero, radius: radius - line / 2))
        setLineWidth(line)
        setStrokeColor(color.cgColor)
        strokePath()
    }

    func fillGlow(_ color: NSColor, opacity: Double, at center: CGPoint = .zero, radius: CGFloat) {
        fillGradient(from: color.withAlphaComponent(opacity), to: color.withAlphaComponent(0), center: center, radius: radius)
    }

    func fillGradient(from: NSColor, to: NSColor, center: CGPoint, radius: CGFloat) {
        guard let gradient = gradient(from, to) else { return }
        drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius,
                           options: to.alphaComponent > 0 ? .drawsAfterEndLocation : [])
    }

    func fillGradient(from: NSColor, at start: CGPoint, to: NSColor, at end: CGPoint) {
        guard let gradient = gradient(from, to) else { return }
        drawLinearGradient(gradient, start: start, end: end, options: [])
    }

    private func gradient(_ from: NSColor, _ to: NSColor) -> CGGradient? {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [from.cgColor, to.cgColor] as CFArray, locations: nil)
    }
}
