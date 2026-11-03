import SwiftUI

// Two posts side by side. A person decides, never the app.
struct MatchReviewView: View {
  @EnvironmentObject var store: Store
  @Environment(\.dismiss) private var dismiss
  let match: Match

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: Space.xl) {
          Text("Same person?")
            .font(.largeTitle.weight(.semibold))
          ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Space.l) { sides }
            VStack(spacing: Space.l) { sides }
          }
          Text("Check the details or call the contact before you confirm. Confirming tells every phone on the board that \(match.missing.name) is found")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 440)
        }
        .padding(Space.xl)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
      }
      .background(Palette.background)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
      }
      .safeAreaInset(edge: .bottom) {
        GlassEffectContainer(spacing: Space.m) {
          HStack(spacing: Space.m) {
            Button {
              store.dismiss(match)
              dismiss()
            } label: { Text("Not them").frame(maxWidth: .infinity).frame(height: 32) }
              .buttonStyle(.glass)
            Button {
              store.confirm(match)
              dismiss()
            } label: { Text("Yes, mark found").frame(maxWidth: .infinity).frame(height: 32) }
              .buttonStyle(.glassProminent).tint(Palette.safe)
          }
          .frame(maxWidth: 520)
        }
        .padding(Space.l)
      }
    }
    .presentationSizing(.page)
  }

  @ViewBuilder private var sides: some View {
    side(match.missing)
    side(match.safe)
  }

  private func side(_ p: Person) -> some View {
    VStack(alignment: .leading, spacing: Space.m) {
      StatusLabel(status: p.status)
      HStack(spacing: Space.m) {
        Avatar(person: p, size: 52)
        VStack(alignment: .leading) {
          Text(p.name).font(.title3.weight(.semibold))
          if let age = p.age { Text("\(age) years old").foregroundStyle(.secondary) }
        }
      }
      Label(p.place, systemImage: "mappin").font(.subheadline)
      Text(p.note).font(.subheadline).foregroundStyle(.secondary)
      Text("by \(p.postedBy), \(p.postedAt.formatted(.relative(presentation: .named)))")
        .font(.caption).foregroundStyle(.secondary)
    }
    .padding(Space.l)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Palette.card, in: .rect(cornerRadius: Radius.card))
    .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(p.status.color.opacity(0.35)))
  }
}
