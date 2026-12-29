import AppKit
import CoreGraphics

let size: CGFloat = 1024
let rect = CGRect(x: 0, y: 0, width: size, height: size)

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(size),
    pixelsHigh: Int(size),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fatalError("Failed to create bitmap")
}

NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = ctx
let cg = ctx.cgContext

cg.clear(rect)

// 1. Clean macOS dark squircle background
let inset: CGFloat = 96
let cardRect = rect.insetBy(dx: inset, dy: inset)
let cornerRadius: CGFloat = 185
let bgPath = NSBezierPath(roundedRect: cardRect, xRadius: cornerRadius, yRadius: cornerRadius)

cg.saveGState()
bgPath.addClip()
let bgColors = [
    NSColor(calibratedRed: 0.13, green: 0.15, blue: 0.19, alpha: 1.0).cgColor,
    NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.10, alpha: 1.0).cgColor
] as CFArray
let colorSpace = CGColorSpaceCreateDeviceRGB()
let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0])!
cg.drawLinearGradient(
    bgGradient,
    start: CGPoint(x: size / 2, y: cardRect.maxY),
    end: CGPoint(x: size / 2, y: cardRect.minY),
    options: []
)
cg.restoreGState()

// Subtle rim highlight
cg.saveGState()
NSColor(white: 1.0, alpha: 0.11).setStroke()
bgPath.lineWidth = 6
bgPath.stroke()
cg.restoreGState()

// 2. Crisp modern geometric "M" (clean tech style, straight legs, NOT McD arches)
let mPath = CGMutablePath()
let mLeftX: CGFloat = 290
let mRightX: CGFloat = 734
let mCenterX: CGFloat = 512
let mBottomY: CGFloat = 465
let mTopY: CGFloat = 775
let mMidY: CGFloat = 555

mPath.move(to: CGPoint(x: mLeftX, y: mBottomY))
mPath.addLine(to: CGPoint(x: mLeftX, y: mTopY))
mPath.addLine(to: CGPoint(x: mCenterX, y: mMidY))
mPath.addLine(to: CGPoint(x: mRightX, y: mTopY))
mPath.addLine(to: CGPoint(x: mRightX, y: mBottomY))

cg.saveGState()
cg.setStrokeColor(NSColor(calibratedRed: 0.96, green: 0.97, blue: 0.99, alpha: 1.0).cgColor)
cg.setLineWidth(66)
cg.setLineCap(.round)
cg.setLineJoin(.round)
cg.addPath(mPath)
cg.strokePath()
cg.restoreGState()

// 3. Bar-chart / system monitor graph underneath the M (5 sleek vertical bars)
let barHeights: [CGFloat] = [78, 138, 102, 168, 122]
let barColors: [NSColor] = [
    NSColor(calibratedRed: 0.22, green: 0.74, blue: 0.97, alpha: 1.0), // Sky Blue
    NSColor(calibratedRed: 0.20, green: 0.83, blue: 0.60, alpha: 1.0), // Emerald
    NSColor(calibratedRed: 0.22, green: 0.74, blue: 0.97, alpha: 1.0), // Sky Blue
    NSColor(calibratedRed: 0.38, green: 0.65, blue: 0.98, alpha: 1.0), // Blue
    NSColor(calibratedRed: 0.20, green: 0.83, blue: 0.60, alpha: 1.0), // Emerald
]

let barCount = barHeights.count
let barWidth: CGFloat = 72
let barGap: CGFloat = 34
let totalBarsWidth = CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * barGap
let startX = (size - totalBarsWidth) / 2.0
let chartBaseY: CGFloat = 205

for i in 0..<barCount {
    let x = startX + CGFloat(i) * (barWidth + barGap)
    let h = barHeights[i]
    let barRect = CGRect(x: x, y: chartBaseY, width: barWidth, height: h)
    let barPath = NSBezierPath(roundedRect: barRect, xRadius: 22, yRadius: 22)
    barColors[i].setFill()
    barPath.fill()
}

NSGraphicsContext.restoreGraphicsState()

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon_1024.png"
if let png = rep.representation(using: .png, properties: [:]) {
    try png.write(to: URL(fileURLWithPath: outPath))
    print("Generated icon:", outPath)
}
