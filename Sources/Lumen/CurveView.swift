import SwiftUI

/// The active profile's light → brightness curve, with a dot where the room and the
/// screen are now. While the screen glides, or after a manual change, the dot sits off
/// the curve.
struct CurveView: View {
    let profile: BrightnessProfile
    let lift: Double
    let reading: Reading?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Full daylight indoors; every profile has reached its ceiling well before.
    private static let maxLux = 10_000.0
    private static let ticks = [10.0, 100, 1000]
    private static let dotSize: CGFloat = 9

    var body: some View {
        VStack(spacing: 3) {
            GeometryReader { geometry in
                let size = geometry.size
                ZStack {
                    ForEach(Self.ticks, id: \.self) { tick in
                        let x = Self.x(LogLux.from(lux: tick), in: size)
                        Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: size.height)) }
                            .stroke(.primary.opacity(0.08), lineWidth: 1)
                    }
                    CurveShape(profile: profile, lift: lift, isClosed: true)
                        .fill(LinearGradient(colors: [.sun.opacity(0.35), .sun.opacity(0.03)],
                                             startPoint: .top, endPoint: .bottom))
                    CurveShape(profile: profile, lift: lift, isClosed: false)
                        .stroke(Color.sun, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    if let reading {
                        Circle()
                            .fill(.white)
                            .overlay(Circle().stroke(Color.sun, lineWidth: 2.5))
                            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                            .frame(width: Self.dotSize, height: Self.dotSize)
                            .position(Self.point(logLux: reading.logLux, level: reading.level, in: size))
                            .animation(reduceMotion ? nil : .reading, value: reading)
                    }
                }
                .saturation(reading == nil ? 0 : 1)
                .opacity(reading == nil ? 0.5 : 1)
            }
            GeometryReader { geometry in
                ForEach(Self.ticks, id: \.self) { tick in
                    Text(tick == Self.ticks.last ? "\(tick.formatted()) lux" : tick.formatted())
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                        .fixedSize()
                        .position(x: Self.x(LogLux.from(lux: tick), in: geometry.size), y: 6)
                }
            }
            .frame(height: 12)
        }
        .accessibilityHidden(true)           // the readout above says the same in words
    }

    fileprivate static func x(_ logLux: Double, in size: CGSize) -> CGFloat {
        size.width * min(1, max(0, logLux / LogLux.from(lux: maxLux)))
    }

    fileprivate static func point(logLux: Double, level: Double, in size: CGSize) -> CGPoint {
        CGPoint(x: x(logLux, in: size), y: size.height * (1 - level))
    }

    private struct CurveShape: Shape {
        let profile: BrightnessProfile
        var lift: Double
        let isClosed: Bool

        var animatableData: Double {
            get { lift }
            set { lift = newValue }
        }

        func path(in rect: CGRect) -> Path {
            let samples = max(2, Int(rect.width / 3))    // a point every 3 points looks smooth
            let points = (0...samples).map { index in
                let logLux = LogLux.from(lux: CurveView.maxLux) * Double(index) / Double(samples)
                return CurveView.point(logLux: logLux, level: profile.level(forLogLux: logLux, lift: lift), in: rect.size)
            }
            return Path { path in
                path.addLines(points)
                guard isClosed else { return }
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }
}

extension Color {
    /// The orange of the app icon.
    static let sun = Color(red: 1.0, green: 0.58, blue: 0.13)
}
