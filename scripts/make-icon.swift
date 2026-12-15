// Draws the app icon: a sun half-set on a dark horizon.
// Usage: swift scripts/make-icon.swift <output.png>
import AppKit

let side = 1024
guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: make-icon.swift <output.png>\n".utf8))
    exit(2)
}

let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
let context = NSGraphicsContext.current!.cgContext
let space = CGColorSpaceCreateDeviceRGB()

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}

func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
}

// The standard macOS icon body: an 824 pt rounded square inside a 1024 pt canvas.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
context.addPath(CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil))
context.clip()

let horizon: CGFloat = 430
let center = CGPoint(x: 512, y: horizon)

// Sky: near-black at the top, ember red at the horizon.
context.drawLinearGradient(
    gradient([(0, color(0.30, 0.07, 0.04)), (0.45, color(0.13, 0.05, 0.06)), (1, color(0.05, 0.03, 0.05))]),
    start: CGPoint(x: 512, y: horizon), end: CGPoint(x: 512, y: body.maxY), options: []
)

// Glow spreading up from the sun.
context.drawRadialGradient(
    gradient([(0, color(1.0, 0.45, 0.12, 0.85)), (0.45, color(0.90, 0.22, 0.08, 0.35)), (1, color(0.6, 0.1, 0.05, 0))]),
    startCenter: center, startRadius: 0, endCenter: center, endRadius: 520, options: []
)

// The sun itself, cut off at the horizon.
context.saveGState()
context.clip(to: CGRect(x: body.minX, y: horizon, width: body.width, height: body.height))
let sunRadius: CGFloat = 215
context.addEllipse(in: CGRect(x: center.x - sunRadius, y: center.y - sunRadius, width: sunRadius * 2, height: sunRadius * 2))
context.clip()
context.drawLinearGradient(
    gradient([(0, color(1.0, 0.36, 0.14)), (0.55, color(1.0, 0.62, 0.22)), (1, color(1.0, 0.86, 0.55))]),
    start: CGPoint(x: 512, y: horizon), end: CGPoint(x: 512, y: horizon + sunRadius), options: []
)
context.restoreGState()

// Ground below the horizon, with the sun's light lying across it in shrinking bars.
context.setFillColor(color(0.045, 0.03, 0.035))
context.fill(CGRect(x: body.minX, y: body.minY, width: body.width, height: horizon - body.minY))

let bars: [(offset: CGFloat, halfWidth: CGFloat, height: CGFloat, alpha: CGFloat)] = [
    (34, 250, 26, 0.95), (88, 190, 22, 0.70), (136, 130, 18, 0.46), (178, 76, 14, 0.26),
]
for bar in bars {
    let rect = CGRect(x: center.x - bar.halfWidth, y: horizon - bar.offset - bar.height, width: bar.halfWidth * 2, height: bar.height)
    context.addPath(CGPath(roundedRect: rect, cornerWidth: bar.height / 2, cornerHeight: bar.height / 2, transform: nil))
    context.setFillColor(color(1.0, 0.47, 0.16, bar.alpha))
    context.fillPath()
}

context.flush()
let png = bitmap.representation(using: .png, properties: [:])!
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
