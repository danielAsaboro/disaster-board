import SwiftUI

struct PersonDetailView: View {
  @EnvironmentObject var store: Store
  let id: String
  @State private var updating: PersonStatus?
  @State private var reviewing: Match?

  private var person: Person? { store.people.first { $0.id == id } }

  var body: some View {
    if let person {
      ScrollView {
        VStack(alignment: .leading, spacing: Space.xl) {
          notice(person)

          if let match = store.matches.first(where: { $0.missing.id == id }) {
            MatchBanner(match: match) { reviewing = match }
          }

          if !person.updates.isEmpty {
            section("Updates") {
              VStack(alignment: .leading, spacing: Space.l) {
                ForEach(person.updates.reversed()) { u in
                  HStack(alignment: .top, spacing: Space.m) {
                    Image(systemName: u.status.symbol).foregroundStyle(u.status.color).font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                      Text("\(u.status.title) · \(u.by)").font(.subheadline.weight(.medium))
                      if !u.note.isEmpty { Text(u.note).font(.subheadline) }
                      Text(u.at, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
                    }
                  }
                }
              }
            }
          }

          section("How this reached you") {
            HopTrail(hops: person.hops, waiting: person.waiting)
          }
        }
        .padding(Space.xl)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
      }
      .background(Palette.background)
      .navigationTitle(person.name)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          ShareLink(item: "\(person.name), \(person.status.title.lowercased()). \(person.place). \(person.note)")
        }
      }
      .safeAreaInset(edge: .bottom) { actions(person) }
      .sheet(item: $reviewing) { MatchReviewView(match: $0) }
      .sheet(item: $updating) { status in
        UpdateSheet(person: person, status: status)
      }
    } else {
      ContentUnavailableView("Post removed", systemImage: "person.slash")
    }
  }

  // The notice: the one card on this screen that carries colour.
  private func notice(_ p: Person) -> some View {
    VStack(alignment: .leading, spacing: Space.l) {
      HStack(alignment: .top) {
        Avatar(person: p, size: 72)
        Spacer()
        StatusLabel(status: p.status)
          .padding(.horizontal, Space.m)
          .frame(height: 32)
          .background(p.status.color.opacity(0.12), in: .capsule)
      }
      VStack(alignment: .leading, spacing: Space.xs) {
        Text(p.name).font(.largeTitle.weight(.semibold))
        if let age = p.age { Text("\(age) years old").foregroundStyle(.secondary) }
      }
      Divider()
      Grid(alignment: .leading, horizontalSpacing: Space.l, verticalSpacing: Space.m) {
        GridRow {
          Text(p.status == .missing ? "Last seen" : "Now at").foregroundStyle(.secondary)
          Text(p.place)
        }
        if !p.note.isEmpty {
          GridRow(alignment: .top) {
            Text("Details").foregroundStyle(.secondary)
            Text(p.note)
          }
        }
        GridRow {
          Text("Posted by").foregroundStyle(.secondary)
          Text("\(p.postedBy), \(p.postedAt.formatted(.relative(presentation: .named)))")
        }
        if let contact = p.contact {
          GridRow {
            Text("Contact").foregroundStyle(.secondary)
            Link(contact, destination: URL(string: "tel:\(contact.filter(\.isNumber))")!)
              .monospacedDigit()
          }
        }
      }
      .font(.body)
    }
    .padding(Space.xl)
    .background(Palette.card)
    .overlay(alignment: .top) { Rectangle().fill(p.status.color).frame(height: 6) }
    .clipShape(.rect(cornerRadius: Radius.sheet))
    .overlay(RoundedRectangle(cornerRadius: Radius.sheet).strokeBorder(Palette.hairline))
  }

  private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
    VStack(alignment: .leading, spacing: Space.m) {
      Text(title).font(.headline)
      Card { content() }
    }
  }

  @ViewBuilder private func actions(_ p: Person) -> some View {
    GlassEffectContainer(spacing: Space.m) {
      HStack(spacing: Space.m) {
        switch p.status {
        case .missing:
          Button { updating = .found } label: { Label("Mark found", systemImage: "checkmark").frame(maxWidth: .infinity).frame(height: 32) }
            .buttonStyle(.glassProminent).tint(Palette.safe)
          Button { updating = .missing } label: { Label("I saw them", systemImage: "eye").frame(maxWidth: .infinity).frame(height: 32) }
            .buttonStyle(.glass)
        case .safe, .found:
          Button { updating = .missing } label: { Label("Report missing again", systemImage: "exclamationmark.triangle").frame(maxWidth: .infinity).frame(height: 32) }
            .buttonStyle(.glass)
        }
      }
      .frame(maxWidth: 520)
    }
    .padding(Space.l)
  }
}


struct UpdateSheet: View {
  @EnvironmentObject var store: Store
  @Environment(\.dismiss) private var dismiss
  let person: Person
  let status: PersonStatus
  @State private var note = ""

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField(status == .found ? "Where they are now, who is with them" : "Where and when you saw them", text: $note, axis: .vertical)
            .accessibilityIdentifier("updateNote")
            .lineLimit(3...6)
        }
      }
      .navigationTitle(status == .found ? "Mark \(person.name) found" : "Add a sighting")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Post") {
            store.update(person, to: status == .found ? .found : person.status, note: note)
            dismiss()
          }
          .disabled(status != .found && note.isEmpty)
        }
      }
    }
    .presentationDetents([.medium])
  }
}
