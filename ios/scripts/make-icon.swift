// Draws the app icon: someone above the waterline, on deep flood-water blue.
// Run: swift scripts/make-icon.swift app/Assets.xcassets/AppIcon.appiconset/icon.png
import AppKit

let size = 1024.0
let out = CommandLine.arguments[1]
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
ctx.translateBy(x: 0, y: size)
ctx.scaleBy(x: 1, y: -1)

func rgb(_ r: Double, _ g: Double, _ b: Double) -> CGColor { CGColor(red: r / 255, green: g / 255, blue: b / 255, alpha: 1) }

// Sky above, water below: one blue, two depths.
let waterY = size * 0.60
ctx.setFillColor(rgb(26, 41, 64)); ctx.fill(CGRect(x: 0, y: 0, width: size, height: waterY))
ctx.setFillColor(rgb(16, 30, 50)); ctx.fill(CGRect(x: 0, y: waterY, width: size, height: size - waterY))

// The person: head and shoulders in signal orange, standing on the line.
let orange = rgb(255, 106, 51)
ctx.setFillColor(orange)
ctx.fillEllipse(in: CGRect(x: size * 0.40, y: size * 0.20, width: size * 0.20, height: size * 0.20))
let body = CGMutablePath()
body.move(to: CGPoint(x: size * 0.31, y: waterY))
body.addCurve(to: CGPoint(x: size * 0.69, y: waterY),
              control1: CGPoint(x: size * 0.32, y: size * 0.40), control2: CGPoint(x: size * 0.68, y: size * 0.40))
body.closeSubpath()
ctx.addPath(body); ctx.fillPath()

// The waterline.
let wave = CGMutablePath()
let x0 = -size * 0.05, w = size * 1.1, step = w / 3, amp = size * 0.045
wave.move(to: CGPoint(x: x0, y: waterY))
for i in 0..<3 {
  let a = x0 + Double(i) * step
  wave.addCurve(to: CGPoint(x: a + step, y: waterY),
                control1: CGPoint(x: a + step * 0.35, y: waterY - amp), control2: CGPoint(x: a + step * 0.65, y: waterY + amp))
}
ctx.addPath(wave)
ctx.setStrokeColor(rgb(240, 244, 248)); ctx.setLineWidth(size * 0.05); ctx.setLineCap(.round); ctx.strokePath()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
