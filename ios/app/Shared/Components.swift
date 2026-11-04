import SwiftUI

// The mark: someone above the waterline.
struct LogoMark: View {
  var size: CGFloat = 32
  var ink: Color = .primary

  var body: some View {
    Canvas { ctx, s in
      let w = s.width
      ctx.fill(
        Path(ellipseIn: CGRect(x: w * 0.38, y: w * 0.14, width: w * 0.24, height: w * 0.24)),
        with: .color(Palette.accent))
      var body = Path()
      body.move(to: CGPoint(x: w * 0.28, y: w * 0.62))
      body.addCurve(
        to: CGPoint(x: w * 0.72, y: w * 0.62),
        control1: CGPoint(x: w * 0.30, y: w * 0.40), control2: CGPoint(x: w * 0.70, y: w * 0.40))
      body.closeSubpath()
      ctx.fill(body, with: .color(Palette.accent))
      ctx.stroke(WaveLine().path(in: CGRect(x: w * 0.08, y: w * 0.62, width: w * 0.84, height: w * 0.16)),
                 with: .color(ink), style: StrokeStyle(lineWidth: w * 0.075, lineCap: .round))
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

struct WaveLine: Shape {
  var waves = 2

  func path(in rect: CGRect) -> Path {
    var p = Path()
    let step = rect.width / CGFloat(waves)
    p.move(to: CGPoint(x: rect.minX, y: rect.midY))
    for i in 0..<waves {
      let x0 = rect.minX + CGFloat(i) * step
      p.addCurve(
        to: CGPoint(x: x0 + step, y: rect.midY),
        control1: CGPoint(x: x0 + step * 0.35, y: rect.minY),
        control2: CGPoint(x: x0 + step * 0.65, y: rect.maxY))
    }
    return p
  }
}

struct Wordmark: View {
  var body: some View {
    HStack(spacing: Space.s) {
      LogoMark(size: 28)
      Text("Waterline").font(.title3.weight(.semibold))
    }
    .accessibilityElement(children: .combine)
  }
}

struct Avatar: View {
  @EnvironmentObject var store: Store
  let person: Person
  var size: CGFloat = 44
  @State private var image: UIImage?

  var body: some View {
    Text(person.initials)
      .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
      .foregroundStyle(person.status.color)
      .frame(width: size, height: size)
      .background(person.status.color.opacity(0.14), in: .circle)
      .overlay {
        if let image {
          Image(uiImage: image).resizable().scaledToFill().frame(width: size, height: size).clipShape(.circle)
        }
      }
      .task(id: person.photo) {
        image = nil
        if let ref = person.photo { image = await store.photo(ref) }
      }
      .overlay(alignment: .bottomTrailing) {
        if person.status != .missing {
          Image(systemName: "checkmark.circle.fill")
            .font(.system(size: size * 0.32))
            .foregroundStyle(.white, Palette.safe)
            .offset(x: 2, y: 2)
        }
      }
  }
}

struct StatusLabel: View {
  let status: PersonStatus

  var body: some View {
    HStack(spacing: 6) {
      Circle().fill(status.color).frame(width: 8, height: 8)
      Text(status.title)
    }
    .font(.subheadline.weight(.medium))
    .foregroundStyle(status.color)
  }
}

// The signature: how a post reached this phone, phone by phone.
struct HopTrail: View {
  let hops: [Hop]
  var compact = false
  // Ours, and no other phone has it yet.
  var waiting = false

  var body: some View {
    if compact {
      HStack(spacing: 4) {
        ForEach(Array(hops.enumerated()), id: \.offset) { i, _ in
          Circle()
            .fill(i == hops.count - 1 ? Palette.accent : Color.secondary.opacity(0.5))
            .frame(width: 5, height: 5)
          if i < hops.count - 1 {
            Capsule().fill(Color.secondary.opacity(0.3)).frame(width: 8, height: 1.5)
          }
        }
        Text(waiting ? "Only on your phone" : hops.count <= 1 ? "Passed on" : "via \(phones(hops.count - 1))")
          .font(.caption)
          .foregroundStyle(.secondary)
          .padding(.leading, 4)
      }
      .accessibilityElement(children: .combine)
    } else {
      VStack(alignment: .leading, spacing: 0) {
        ForEach(Array(hops.enumerated()), id: \.offset) { i, hop in
          HStack(alignment: .top, spacing: Space.m) {
            VStack(spacing: 0) {
              Circle()
                .fill(i == hops.count - 1 ? Palette.accent : Color.secondary.opacity(0.6))
                .frame(width: 10, height: 10)
                .padding(.top, 5)
              if i < hops.count - 1 {
                Rectangle().fill(Color.secondary.opacity(0.25)).frame(width: 2).frame(maxHeight: .infinity)
              }
            }
            .frame(width: 10)
            HStack {
              Text(i == 0 ? "Posted by \(hop.name)" : (hop.name == "You" ? "Reached you" : "Carried by \(hop.name)"))
                .font(.subheadline)
              Spacer()
              Text(hop.at, format: .relative(presentation: .named))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
            .padding(.bottom, i < hops.count - 1 ? Space.l : 0)
          }
        }
      }
    }
  }
}

struct Card<Content: View>: View {
  @ViewBuilder var content: Content

  var body: some View {
    content
      .padding(Space.l)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(Palette.card, in: .rect(cornerRadius: Radius.card))
      .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Palette.hairline))
  }
}

struct EmptyState: View {
  let symbol: String
  let title: String
  let message: String
  var action: (title: String, run: () -> Void)?

  var body: some View {
    VStack(spacing: Space.m) {
      Image(systemName: symbol)
        .font(.system(size: 40, weight: .light))
        .foregroundStyle(.secondary)
        .padding(.bottom, Space.xs)
      Text(title).font(.title3.weight(.semibold))
      Text(message)
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: 320)
      if let action {
        Button(action.title, action: action.run)
          .buttonStyle(.glassProminent)
          .tint(Palette.accent)
          .padding(.top, Space.s)
      }
    }
    .padding(Space.xxl)
    .frame(maxWidth: .infinity)
  }
}

// Shown at the bottom of every tab: is this phone in touch with anyone?
struct SyncPill: View {
  @EnvironmentObject var store: Store

  var body: some View {
    HStack(spacing: Space.s) {
      icon
      Text(title).font(.subheadline.weight(.medium)).monospacedDigit()
      if store.outbox > 0 {
        Text("\(store.outbox) waiting")
          .font(.caption.weight(.medium))
          .foregroundStyle(.secondary)
      }
    }
    .padding(.horizontal, Space.l)
    .frame(maxWidth: .infinity, minHeight: 40)
    .contentTransition(.numericText())
    .animation(.settle, value: store.sync)
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder private var icon: some View {
    switch store.sync {
    case .alone:
      Image(systemName: "antenna.radiowaves.left.and.right.slash").foregroundStyle(.secondary)
    case .searching:
      ProgressView().controlSize(.small)
    case .syncing:
      Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(Palette.help)
        .symbolEffect(.rotate, options: .repeating)
    case .upToDate:
      Circle().fill(Palette.safe).frame(width: 8, height: 8)
    }
  }

  private var title: String {
    switch store.sync {
    case .alone: "No phones nearby"
    case .searching: "Looking for phones"
    case .syncing(let p): "Syncing \(Int(p * 100))%"
    case .upToDate: phones(store.peers.filter(\.connected).count) + " nearby"
    }
  }
}

// "1 phone", "3 phones"
func phones(_ n: Int) -> String { n == 1 ? "1 phone" : "\(n) phones" }
