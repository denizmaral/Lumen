import AppKit
import SwiftUI

/// How bright the room feels: 0 in a dark one, 1 in a bright one. The icons follow the room
/// and not the screen, because a dim profile keeps the screen dark in full light.
enum Shine {
    /// In lux: a very dark room with only a screen on (recorded), and the light office work
    /// is planned for (EN 12464-1).
    private static let dark = LogLux.from(lux: 10), bright = LogLux.from(lux: 500)

    static func amount(for reading: Reading) -> Double {
        min(1, max(0, (reading.logLux - dark) / (bright - dark)))
    }
}

/// The looks the user can choose for the menu bar. The raw values are saved.
enum IconStyle: String, CaseIterable, Identifiable {
    case sun, sky, sunrise, orb, moon, dial, capsule

    var id: Self { self }

    var name: String {
        switch self {
        case .sun: "Sun"
        case .sky: "Sky"
        case .sunrise: "Sunrise"
        case .orb: "Orb"
        case .moon: "Moon and sun"
        case .dial: "Dial"
        case .capsule: "Capsule"
        }
    }

    var drawing: any IconDrawing.Type {
        switch self {
        case .sun: SunIcon.self
        case .sky: SkyIcon.self
        case .sunrise: SunriseIcon.self
        case .orb: OrbIcon.self
        case .moon: MoonIcon.self
        case .dial: DialIcon.self
        case .capsule: CapsuleIcon.self
        }
    }
}

/// What an icon has to say.
struct IconLook: Hashable {
    var amount: Double?                      // 0...1, what the style shows; nil when unknown
    var isActive: Bool                       // Lumen is steering the screen
}

/// One style's drawing. All of them use points of the menu bar, with the origin in the
/// middle of the icon and the y axis pointing up.
protocol IconDrawing {
    /// The size the eye sees and layouts use…
    static var size: CGSize { get }
    /// …and how far a glow may reach beyond it.
    static var margin: CGFloat { get }
    /// Drawn in one ink, which macOS picks to suit the menu bar.
    static var isMonochrome: Bool { get }
    static var showsPercent: Bool { get }
    /// How many looks there are between dark and bright.
    static var steps: Int { get }
    static func amount(for reading: Reading) -> Double
    /// `ink` is the text color, for monochrome styles.
    static func draw(_ look: IconLook, in context: CGContext, ink: NSColor)
}

extension IconDrawing {
    static var margin: CGFloat { 0 }
    static var isMonochrome: Bool { false }
    static var showsPercent: Bool { false }
    /// Two for each ray of the sun; finer changes can't be seen at this size.
    static var steps: Int { 2 * SunIcon.rayCount }
    static func amount(for reading: Reading) -> Double { Shine.amount(for: reading) }

    static var canvas: CGSize { CGSize(width: size.width + 2 * margin, height: size.height + 2 * margin).wholePoints }
}

extension CGSize {
    /// Rounded up. An image with a fraction of a point would be resampled, which blurs it.
    var wholePoints: CGSize { CGSize(width: width.rounded(.up), height: height.rounded(.up)) }
}

/// The icon as the menu bar shows it: an image with a limited number of looks, so the menu
/// bar redraws only when the difference can be seen.
struct MenuBarIcon: Hashable {
    let style: IconStyle
    let look: IconLook
    let isDimmed: Bool
    let hasUpdate: Bool

    private static let dimmedOpacity = 0.5

    init(style: IconStyle, status: BrightnessController.Status, reading: Reading?, hasUpdate: Bool = false) {
        let drawing = style.drawing, steps = Double(drawing.steps)
        self.style = style
        look = IconLook(amount: reading.map { (drawing.amount(for: $0) * steps).rounded() / steps },
                        isActive: status == .following && reading != nil)
        isDimmed = status == .off || status == .unavailable
        self.hasUpdate = hasUpdate
    }

    @MainActor private static var cache: [MenuBarIcon: NSImage] = [:]   // small images, a few hundred at most

    @MainActor var image: NSImage {
        if let cached = Self.cache[self] { return cached }
        let drawing = style.drawing, look = look, hasUpdate = hasUpdate, opacity = isDimmed ? Self.dimmedOpacity : 1
        let size = hasUpdate ? UpdateBadge.canvas(for: drawing) : drawing.canvas
        let image = NSImage(size: size, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.translateBy(x: rect.midX, y: rect.midY)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.saveGState()
            context.setAlpha(opacity)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            drawing.draw(look, in: context, ink: .black)
            context.endTransparencyLayer()
            context.restoreGState()
            if hasUpdate { UpdateBadge.draw(on: drawing, in: context, ink: .black) }
            context.endTransparencyLayer()
            return true
        }
        image.isTemplate = drawing.isMonochrome
        Self.cache[self] = image
        return image
    }
}

/// An icon in the window, as large as fits in `box`. Its amount can be animated.
struct IconView: View, Animatable {
    let style: IconStyle
    var look: IconLook
    let box: CGSize
    @Environment(\.colorScheme) private var colorScheme

    init(style: IconStyle, look: IconLook, box: CGSize) {
        self.style = style
        self.look = look
        self.box = box
    }

    nonisolated var animatableData: Double {
        get { look.amount ?? 0 }
        set { if look.amount != nil { look.amount = newValue } }
    }

    var body: some View {
        let drawing = style.drawing, ink: NSColor = colorScheme == .dark ? .white : .black
        let scale = min(box.width / drawing.size.width, box.height / drawing.size.height)
        Canvas { context, size in
            context.withCGContext { context in
                context.translateBy(x: size.width / 2, y: size.height / 2)
                context.scaleBy(x: scale, y: -scale)
                drawing.draw(look, in: context, ink: ink)
            }
        }
        .frame(width: drawing.canvas.width * scale, height: drawing.canvas.height * scale)
        .frame(width: box.width, height: box.height)     // a glow reaches over the edge
    }
}
