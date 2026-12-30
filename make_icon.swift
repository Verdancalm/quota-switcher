import AppKit
import Foundation

// Generate a sleek 1024x1024 macOS app icon PNG (exact pixel dimensions)
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: 1024,
    pixelsHigh: 1024,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
rep.size = NSSize(width: 1024, height: 1024)

NSGraphicsContext.saveGraphicsState()
let graphicsContext = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = graphicsContext
let ctx = graphicsContext.cgContext

// Rounded squircle background with purple-to-blue gradient
let rect = CGRect(x: 64, y: 64, width: 896, height: 896)
let path = CGPath(roundedRect: rect, cornerWidth: 200, cornerHeight: 200, transform: nil)
ctx.addPath(path)
ctx.clip()

let colors = [
    NSColor(calibratedRed: 0.42, green: 0.31, blue: 0.96, alpha: 1.0).cgColor,
    NSColor(calibratedRed: 0.12, green: 0.56, blue: 0.97, alpha: 1.0).cgColor
] as CFArray
let colorSpace = CGColorSpaceCreateDeviceRGB()
let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0])!
ctx.drawLinearGradient(
    gradient,
    start: CGPoint(x: 64, y: 960),
    end: CGPoint(x: 960, y: 64),
    options: []
)

// Subtle glass inner pill (toggle switch shape)
let pillRect = CGRect(x: 212, y: 362, width: 600, height: 300)
let pillPath = CGPath(roundedRect: pillRect, cornerWidth: 150, cornerHeight: 150, transform: nil)
ctx.setFillColor(NSColor.white.withAlphaComponent(0.22).cgColor)
ctx.addPath(pillPath)
ctx.fillPath()

ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.55).cgColor)
ctx.setLineWidth(14)
ctx.addPath(pillPath)
ctx.strokePath()

// Toggle knob on right
let knobRect = CGRect(x: 536, y: 392, width: 240, height: 240)
ctx.setFillColor(NSColor.white.cgColor)
ctx.fillEllipse(in: knobRect)

// Sparkle star inside knob
let star = NSBezierPath()
let cx: CGFloat = 656, cy: CGFloat = 512, rOut: CGFloat = 70, rIn: CGFloat = 24
for i in 0..<8 {
    let angle = CGFloat(i) * .pi / 4.0
    let r = (i % 2 == 0) ? rOut : rIn
    let pt = CGPoint(x: cx + cos(angle) * r, y: cy + sin(angle) * r)
    if i == 0 { star.move(to: pt) } else { star.line(to: pt) }
}
star.close()
NSColor(calibratedRed: 0.24, green: 0.45, blue: 0.96, alpha: 1.0).setFill()
star.fill()

// Left dot indicator
let leftDot = CGRect(x: 292, y: 452, width: 120, height: 120)
ctx.setFillColor(NSColor.white.withAlphaComponent(0.75).cgColor)
ctx.fillEllipse(in: leftDot)

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fatalError("Failed to render PNG")
}

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
try png.write(to: URL(fileURLWithPath: outPath))
print("Icon generated at \(outPath)")
