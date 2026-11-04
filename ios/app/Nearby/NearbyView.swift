import SwiftUI

struct NearbyView: View {
  @EnvironmentObject var store: Store
  @State private var sharing = UserDefaults.standard.bool(forKey: "share")

  private var connected: [Peer] { store.peers.filter(\.connected) }
  private var earlier: [Peer] { store.peers.filter { !$0.connected } }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: Space.xl) {
          Radar(peers: connected, searching: store.sync == .searching)
            .frame(height: 300)
            .frame(maxWidth: .infinity)

          HStack(spacing: Space.l) {
            stat("\(connected.count)", "Phones")
            stat("\(store.outbox)", "Waiting")
            stat("\(store.people.count + store.help.count)", "Posts")
          }
          .fixedSize(horizontal: false, vertical: true)

          if store.sync == .alone {
            Card {
              Label {
                VStack(alignment: .leading, spacing: Space.xs) {
                  Text("You're on your own for now").font(.headline)
                  Text("Your posts are safe on this phone. Walk toward a shelter, a boat or a group, and they go out as soon as another phone on the board is in range")
                    .font(.subheadline).foregroundStyle(.secondary)
                }
              } icon: {
                Image(systemName: "figure.walk").foregroundStyle(Palette.accent)
              }
            }
          }

          if !earlier.isEmpty {
            VStack(alignment: .leading, spacing: Space.m) {
              Text("Met earlier").font(.headline)
              Card {
                VStack(spacing: Space.m) {
                  ForEach(earlier) { peer in
                    HStack {
                      Image(systemName: "iphone").foregroundStyle(.secondary).frame(width: 24)
                      Text(peer.name)
                      Spacer()
                      if peer.postsShared > 0 { Text("\(peer.postsShared) posts").foregroundStyle(.secondary).monospacedDigit() }
                      Text(peer.lastSeen, format: .relative(presentation: .named))
                        .font(.caption).foregroundStyle(.secondary).frame(width: 90, alignment: .trailing)
                    }
                    .font(.subheadline)
                    if peer != earlier.last { Divider() }
                  }
                }
              }
            }
          }
        }
        .padding(.horizontal, Space.xl)
        .padding(.bottom, Space.xxl)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
      }
      .background(Palette.background)
      .navigationTitle("Nearby")
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Button("Share board", systemImage: "qrcode") { sharing = true }
        }
      }
      .sheet(isPresented: $sharing) {
        NavigationStack {
          ShareBoardView().toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { sharing = false } }
          }
        }
          .presentationDetents([.large])
      }
    }
  }

  private func stat(_ value: String, _ label: String) -> some View {
    VStack(alignment: .leading, spacing: Space.xs) {
      Text(value).font(.system(size: 28, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
      Text(label).font(.footnote).foregroundStyle(.secondary)
    }
    .padding(Space.l)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Palette.card, in: .rect(cornerRadius: Radius.card))
    .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Palette.hairline))
  }
}

// The moment on this tab: you in the middle, phones in range around you,
// lines for the ones you are swapping posts with right now.
struct Radar: View {
  let peers: [Peer]
  let searching: Bool

  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / 30, paused: !searching && peers.isEmpty)) { tl in
      let t = tl.date.timeIntervalSinceReferenceDate
      Canvas { ctx, size in
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let r = min(size.width, size.height) / 2 - 8
        for i in 1...3 {
          let rr = r * CGFloat(i) / 3
          ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                     with: .color(.secondary.opacity(0.18)), lineWidth: 1)
        }
        if searching {
          let p = CGFloat(t.truncatingRemainder(dividingBy: 2) / 2)
          let rr = r * p
          ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                     with: .color(Palette.accent.opacity(Double(1 - p) * 0.6)), lineWidth: 2)
        }
        for (i, peer) in peers.enumerated() {
          let a = Double(i) * 2.4 - 0.9  // golden-angle steps keep phones apart
          let d = r * (0.55 + 0.3 * CGFloat(i % 2))
          let pt = CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d)
          var line = Path()
          line.move(to: c)
          line.addLine(to: pt)
          ctx.stroke(line, with: .color(Palette.safe.opacity(0.5)),
                     style: StrokeStyle(lineWidth: 1.5, dash: [4, 4], dashPhase: -CGFloat(t * 12)))
          ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 7, y: pt.y - 7, width: 14, height: 14)), with: .color(Palette.safe))
          ctx.draw(Text(peer.name).font(.caption.weight(.medium)), at: CGPoint(x: pt.x, y: pt.y + 18))
        }
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - 10, y: c.y - 10, width: 20, height: 20)), with: .color(Palette.accent))
        ctx.draw(Text("You").font(.caption.weight(.semibold)), at: CGPoint(x: c.x, y: c.y + 22))
      }
    }
    .accessibilityLabel(searching ? "Looking for phones" : "\(peers.count) phones in range")
  }
}
