import SwiftUI

struct BoardView: View {
  @EnvironmentObject var store: Store
  @State private var filter = PersonStatus.missing
  @State private var query = ""
  @State private var composing = UserDefaults.standard.bool(forKey: "compose")
  @State private var reviewing: Match?

  private var shown: [Person] {
    store.people
      .filter { $0.status == filter }
      .filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.place.localizedCaseInsensitiveContains(query) }
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: Space.xl) {
          Picker("Show", selection: $filter) {
            ForEach(PersonStatus.allCases) { s in
              Text("\(s.title) \(store.load == .loaded ? "\(store.count(s))" : "")").tag(s)
            }
          }
          .pickerStyle(.segmented)
          .frame(maxWidth: 480)

          content
        }
        .padding(.horizontal, Space.xl)
        .padding(.bottom, Space.xxl)
      }
      .background(Palette.background)
      .navigationTitle(store.board?.name ?? "Board")
      .searchable(text: $query, prompt: "Name or place")
      .refreshable { await store.connect() }
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Button("New post", systemImage: "plus") { composing = true }
        }
      }
      .navigationDestination(for: Person.self) { PersonDetailView(id: $0.id) }
      .sheet(isPresented: $composing) { ComposeView(initial: filter == .safe ? .safe : .missing) }
      .sheet(item: $reviewing) { MatchReviewView(match: $0) }
    }
  }

  @ViewBuilder private var content: some View {
    switch store.load {
    case .loading:
      grid { ForEach(0..<4, id: \.self) { _ in PersonCard(person: Person.demo[0]).redacted(reason: .placeholder) } }
        .transition(.opacity)
    case .failed:
      EmptyState(
        symbol: "exclamationmark.triangle", title: "Couldn't open the board",
        message: "The posts on this phone may be damaged. Try again, or join from someone nearby",
        action: ("Try again", { Task { await store.connect() } }))
    case .empty, .loaded:
      if filter == .missing && !store.matches.isEmpty && query.isEmpty {
        ForEach(store.matches) { match in
          MatchBanner(match: match) { reviewing = match }
        }
      }
      if shown.isEmpty {
        emptyState
      } else {
        grid {
          ForEach(shown) { person in
            NavigationLink(value: person) { PersonCard(person: person) }
              .buttonStyle(.plain)
          }
        }
      }
    }
  }

  @ViewBuilder private var emptyState: some View {
    if !query.isEmpty {
      EmptyState(symbol: "magnifyingglass", title: "No one called \(query)",
                 message: "Try part of the name, or the place they were last seen")
    } else {
      switch filter {
      case .missing:
        EmptyState(symbol: "person.2", title: "No one reported missing",
                   message: "If you can't reach someone, post them here. Every phone on the board will see it",
                   action: ("Report someone missing", { composing = true }))
      case .safe:
        EmptyState(symbol: "checkmark.shield", title: "No safe reports yet",
                   message: "Let people know you or someone with you is safe",
                   action: ("Post that someone is safe", { composing = true }))
      case .found:
        EmptyState(symbol: "person.crop.circle.badge.checkmark", title: "No one found yet",
                   message: "When a missing person turns up, they move here")
      }
    }
  }

  private func grid<C: View>(@ViewBuilder _ content: () -> C) -> some View {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: Space.l, alignment: .top)], spacing: Space.l, content: content)
  }
}

struct PersonCard: View {
  let person: Person

  var body: some View {
    Card {
      VStack(alignment: .leading, spacing: Space.m) {
        HStack(spacing: Space.m) {
          Avatar(person: person)
          VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
              Text(person.name).font(.headline)
              if let age = person.age { Text("\(age)").foregroundStyle(.secondary) }
            }
            Label(person.place, systemImage: person.status == .missing ? "mappin" : "house")
              .font(.subheadline)
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
          Spacer(minLength: 0)
        }
        if !person.note.isEmpty {
          Text(person.note).font(.subheadline).lineLimit(2)
        }
        HStack {
          HopTrail(hops: person.hops, compact: true, waiting: person.waiting)
          Spacer()
          Text(person.postedAt, format: .relative(presentation: .named))
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
      }
    }
    .contentShape(.rect)
  }
}

struct MatchBanner: View {
  @Environment(\.horizontalSizeClass) private var sizeClass
  let match: Match
  let onReview: () -> Void

  var body: some View {
    Group {
      if sizeClass == .compact {
        VStack(alignment: .leading, spacing: Space.m) {
          summary
          review.frame(maxWidth: .infinity)
        }
      } else {
        HStack(spacing: Space.l) {
          summary
          Spacer(minLength: 0)
          review
        }
      }
    }
    .padding(Space.l)
    .background(Palette.safe.opacity(0.10), in: .rect(cornerRadius: Radius.card))
    .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Palette.safe.opacity(0.25)))
  }

  private var summary: some View {
    HStack(spacing: Space.l) {
      HStack(spacing: -10) {
        Avatar(person: match.missing, size: 40)
        Avatar(person: match.safe, size: 40)
          .overlay(Circle().strokeBorder(Palette.card, lineWidth: 2))
      }
      VStack(alignment: .leading, spacing: 2) {
        Text("Possible match for \(match.missing.name)").font(.headline)
        Text("Someone posted \(match.safe.name) as safe at \(match.safe.place)")
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
    }
  }

  private var review: some View {
    Button(action: onReview) {
      Text("Review").frame(maxWidth: sizeClass == .compact ? .infinity : nil)
    }
    .buttonStyle(.glassProminent)
    .tint(Palette.safe)
  }
}
