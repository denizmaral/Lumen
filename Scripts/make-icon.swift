#!/usr/bin/swift
import AppKit

// Renders Lumen's app icon: a cream sun (disc + rays) on a warm amber-to-orange
// rounded-rect, at 1024x1024. Output path is arg 1 (default ./icon-1024.png).

let size = 1024
guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { exit(1) }

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let W = CGFloat(size)
ctx.clear(CGRect(x: 0, y: 0, width: W, height: W))

// Rounded-rect background with a vertical amber -> orange gradient.
let margin: CGFloat = 96
let rect = CGRect(x: margin, y: margin, width: W - 2 * margin, height: W - 2 * margin)
let radius = rect.width * 0.225
let bg = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
ctx.saveGState()
ctx.addPath(bg)
ctx.clip()
let colors = [
    NSColor(calibratedRed: 1.00, green: 0.83, blue: 0.42, alpha: 1).cgColor,
    NSColor(calibratedRed: 1.00, green: 0.53, blue: 0.10, alpha: 1).cgColor
] as CFArray
let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: W / 2, y: W - margin),
                       end: CGPoint(x: W / 2, y: margin), options: [])
ctx.restoreGState()

// Sun glyph (cream).
let center = CGPoint(x: W / 2, y: W / 2)
let sun = NSColor(calibratedRed: 1.0, green: 0.99, blue: 0.92, alpha: 1).cgColor

ctx.setStrokeColor(sun)
ctx.setLineWidth(48)
ctx.setLineCap(.round)
let rayCount = 8
let rayInner: CGFloat = 250
let rayOuter: CGFloat = 350
for i in 0..<rayCount {
    let a = CGFloat(i) * (.pi * 2 / CGFloat(rayCount))
    ctx.move(to: CGPoint(x: center.x + cos(a) * rayInner, y: center.y + sin(a) * rayInner))
    ctx.addLine(to: CGPoint(x: center.x + cos(a) * rayOuter, y: center.y + sin(a) * rayOuter))
}
ctx.strokePath()

ctx.setFillColor(sun)
let discR: CGFloat = 168
ctx.fillEllipse(in: CGRect(x: center.x - discR, y: center.y - discR, width: discR * 2, height: discR * 2))

NSGraphicsContext.restoreGraphicsState()

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png")
guard let data = rep.representation(using: .png, properties: [:]) else { exit(1) }
try? data.write(to: out)
print("wrote \(out.path)")
