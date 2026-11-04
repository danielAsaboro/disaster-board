import SwiftUI

struct HelpView: View {
  @EnvironmentObject var store: Store
  @State private var kind: HelpKind?
  @State private var composing = false

  private var shown: [HelpPoint] {
    store.help
      .filter { kind == nil || $0.kind == kind }
      .sorted { ($0.status == .closed ? 1 : 0, $1.postedAt) < ($1.status == .closed ? 1 : 0, $0.postedAt) }
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: Space.xl) {
          ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s) {
              chip(nil, title: "All", symbol: "square.grid.2x2")
              ForEach(HelpKind.allCases) { chip($0, title: $0.title, symbol: $0.symbol) }
            }
            .padding(.horizontal, Space.xl)
          }
          .padding(.horizontal, -Space.xl)

          switch store.load {
          case .loading:
            grid { ForEach(0..<4, id: \.self) { _ in HelpCard(point: HelpPoint.demo[0]).redacted(reason: .placeholder) } }
          case .failed:
            EmptyState(symbol: "exclamationmark.triangle", title: "Couldn't open the board", message: "Try again in a moment",
                       action: ("Try again", { Task { await store.connect() } }))
          default:
            if shown.isEmpty {
              EmptyState(symbol: "hand.raised", title: kind == nil ? "No help posted yet" : "No \(kind!.title.lowercased()) posted",
                         message: "If you have a boat, space, food or a generator, post it here",
                         action: ("Offer help", { composing = true }))
            } else {
              grid { ForEach(shown) { HelpCard(point: $0) } }
            }
          }
        }
        .padding(.horizontal, Space.xl)
        .padding(.bottom, Space.xxl)
      }
      .background(Palette.background)
      .navigationTitle("Help")
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Button("Offer help", systemImage: "plus") { composing = true }
        }
      }
      .sheet(isPresented: $composing) { ComposeView(initial: .help) }
    }
  }

  private func chip(_ k: HelpKind?, title: String, symbol: String) -> some View {
    let on = kind == k
    return Button {
      withAnimation(.settle) { kind = k }
    } label: {
      Label(title, systemImage: symbol)
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, Space.m)
        .frame(height: 36)
        .foregroundStyle(on ? Color.white : Color.primary)
        .background(on ? AnyShapeStyle(Palette.help) : AnyShapeStyle(Palette.raised), in: .capsule)
    }
    .buttonStyle(.plain)
  }

  private func grid<C: View>(@ViewBuilder _ content: () -> C) -> some View {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: Space.l, alignment: .top)], spacing: Space.l, content: content)
  }
}

struct HelpCard: View {
  let point: HelpPoint

  var body: some View {
    Card {
      VStack(alignment: .leading, spacing: Space.m) {
        HStack(alignment: .top, spacing: Space.m) {
          Image(systemName: point.kind.symbol)
            .font(.title3)
            .foregroundStyle(Palette.help)
            .frame(width: 44, height: 44)
            .background(Palette.help.opacity(0.12), in: .rect(cornerRadius: 12))
          VStack(alignment: .leading, spacing: 2) {
            Text(point.title).font(.headline)
            Label(point.place, systemImage: "mappin").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
          }
          Spacer(minLength: 0)
          Text(point.status.title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(point.status == .open ? Palette.safe : .secondary)
            .padding(.horizontal, Space.s)
            .frame(height: 24)
            .background((point.status == .open ? Palette.safe : Color.secondary).opacity(0.12), in: .capsule)
        }
        if !point.note.isEmpty { Text(point.note).font(.subheadline) }
        HStack {
          if let contact = point.contact {
            Link(destination: URL(string: "tel:\(contact.filter(\.isNumber))")!) {
              Label(contact, systemImage: "phone.fill").font(.subheadline.weight(.medium)).monospacedDigit()
            }
            .tint(Palette.help)
          } else {
            HopTrail(hops: point.hops, compact: true, waiting: point.waiting)
          }
          Spacer()
          Text(point.postedAt, format: .relative(presentation: .named))
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
      }
    }
    .opacity(point.status == .closed ? 0.55 : 1)
  }
}
