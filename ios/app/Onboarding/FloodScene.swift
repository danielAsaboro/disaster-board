import SwiftUI

// The one rich moment in onboarding: a flooded street at dusk, rooftops
// above the water, and one figure in orange waving from a roof.
struct FloodScene: View {
  @State private var phase: CGFloat = 0

  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
      let t = timeline.date.timeIntervalSinceReferenceDate
      Canvas { ctx, size in
        draw(&ctx, size, t: t)
      }
    }
    .accessibilityLabel("A flooded street with one person waving from a rooftop")
  }

  private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, t: Double) {
    let w = size.width, h = size.height
    let waterY = h * 0.5
    // Buildings scale with the narrower side so a tall iPad doesn't get towers.
    let u = min(w, h * 0.9)

    // Sky: one blue, getting lighter toward the horizon.
    ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
      Gradient(colors: [Color(red: 0.10, green: 0.16, blue: 0.27), Color(red: 0.30, green: 0.40, blue: 0.52)]),
      startPoint: .zero, endPoint: CGPoint(x: 0, y: waterY)))

    // Low sun, half behind the back row.
    let sun = u * 0.14
    ctx.fill(Path(ellipseIn: CGRect(x: w * 0.72, y: waterY - u * 0.30, width: sun, height: sun)),
             with: .color(Color(red: 1, green: 0.78, blue: 0.55).opacity(0.5)))

    // Back row, then front row, both cut off by the water.
    let back: [(CGFloat, CGFloat, CGFloat)] = [(0.02, 0.16, 0.20), (0.22, 0.13, 0.27), (0.52, 0.17, 0.19), (0.80, 0.16, 0.24)]
    for (x, bw, bh) in back {
      house(&ctx, x: w * x, width: w * bw, top: waterY - u * bh, base: waterY + 1, color: Color(red: 0.16, green: 0.21, blue: 0.30))
    }
    let front: [(CGFloat, CGFloat, CGFloat)] = [(-0.04, 0.24, 0.12), (0.36, 0.22, 0.16), (0.70, 0.20, 0.10)]
    for (x, bw, bh) in front {
      house(&ctx, x: w * x, width: w * bw, top: waterY - u * bh, base: waterY + 1,
            color: Color(red: 0.09, green: 0.12, blue: 0.18), window: true)
    }

    // The person, standing on the peak of the middle roof, waving.
    let feet = CGPoint(x: w * (0.36 + 0.11), y: waterY - u * 0.16)
    let s = u * 0.04
    ctx.fill(Path(ellipseIn: CGRect(x: feet.x - s * 0.5, y: feet.y - s * 2.75, width: s, height: s)), with: .color(Palette.accent))
    ctx.fill(Path(roundedRect: CGRect(x: feet.x - s * 0.5, y: feet.y - s * 1.6, width: s, height: s * 1.6), cornerRadius: s * 0.4),
             with: .color(Palette.accent))
    let lift = sin(t * 3) * 0.25
    var arm = Path()
    arm.move(to: CGPoint(x: feet.x + s * 0.35, y: feet.y - s * 1.35))
    arm.addLine(to: CGPoint(x: feet.x + s * (0.9 + lift), y: feet.y - s * 2.5))
    ctx.stroke(arm, with: .color(Palette.accent), style: StrokeStyle(lineWidth: s * 0.32, lineCap: .round))

    // Water: three layers drifting at different speeds.
    let layers: [(Double, Double, Color)] = [
      (0, 0.6, Color(red: 0.22, green: 0.36, blue: 0.52)),
      (u * 0.05, -0.9, Color(red: 0.15, green: 0.27, blue: 0.42)),
      (u * 0.12, 1.2, Color(red: 0.10, green: 0.19, blue: 0.31)),
    ]
    for (offset, speed, color) in layers {
      var p = Path()
      let y0 = waterY + offset
      p.move(to: CGPoint(x: 0, y: h))
      for x in stride(from: 0.0, through: Double(w), by: 6) {
        p.addLine(to: CGPoint(x: x, y: y0 + sin(x / 38 + t * speed) * 4 + sin(x / 17 - t * speed * 0.7) * 2))
      }
      p.addLine(to: CGPoint(x: w, y: h))
      p.closeSubpath()
      ctx.fill(p, with: .color(color))
    }

    // The waterline itself, a thin bright crest on the first layer.
    var crest = Path()
    for x in stride(from: 0.0, through: Double(w), by: 6) {
      let y = waterY + sin(x / 38 + t * 0.6) * 4 + sin(x / 17 - t * 0.42) * 2
      x == 0 ? crest.move(to: CGPoint(x: x, y: y)) : crest.addLine(to: CGPoint(x: x, y: y))
    }
    ctx.stroke(crest, with: .color(.white.opacity(0.35)), lineWidth: 1.5)
  }

  private func house(_ ctx: inout GraphicsContext, x: CGFloat, width: CGFloat, top: CGFloat, base: CGFloat, color: Color, window: Bool = false) {
    var p = Path()
    let roof = width * 0.35
    p.move(to: CGPoint(x: x, y: base))
    p.addLine(to: CGPoint(x: x, y: top + roof))
    p.addLine(to: CGPoint(x: x + width / 2, y: top))
    p.addLine(to: CGPoint(x: x + width, y: top + roof))
    p.addLine(to: CGPoint(x: x + width, y: base))
    p.closeSubpath()
    ctx.fill(p, with: .color(color))
    if window {
      let ws = width * 0.16
      ctx.fill(Path(CGRect(x: x + width * 0.28, y: top + roof + ws * 0.6, width: ws, height: ws)),
               with: .color(Color(red: 1, green: 0.82, blue: 0.55).opacity(0.8)))
    }
  }
}
