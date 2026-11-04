import SwiftUI

struct YouView: View {
  @EnvironmentObject var store: Store
  @State private var confirmLeave = false

  private var mine: [Person] { store.people.filter(\.mine) }
  private var myHelp: [HelpPoint] { store.help.filter(\.mine) }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          HStack(spacing: Space.l) {
            LogoMark(size: 48)
            VStack(alignment: .leading, spacing: 2) {
              Text(store.board?.name ?? "No board").font(.headline)
              Text(store.board?.area ?? "").foregroundStyle(.secondary)
            }
          }
          .padding(.vertical, Space.xs)
          NavigationLink("Share this board") { ShareBoardView() }
        }

        Section("Name on your posts") {
          TextField("Neighbour", text: $store.displayName)
        }

        Section("Your posts") {
          if mine.isEmpty && myHelp.isEmpty {
            Text("Nothing yet").foregroundStyle(.secondary)
          } else {
            ForEach(myHelp) { h in
              HStack {
                Image(systemName: h.kind.symbol).frame(width: 32)
                Text(h.title)
                Spacer()
              }
            }
            ForEach(mine) { p in
              HStack {
                Avatar(person: p, size: 32)
                Text(p.name)
                Spacer()
                StatusLabel(status: p.status)
              }
            }
          }
        }

        if store.mock {
        Section {
          DisclosureGroup("Preview states") {
            Picker("Board", selection: Binding(get: { store.load }, set: { store.preview($0) })) {
              Text("Loading").tag(LoadState.loading)
              Text("Loaded").tag(LoadState.loaded)
              Text("Empty").tag(LoadState.empty)
              Text("Failed").tag(LoadState.failed)
            }
            Picker("Nearby", selection: Binding(get: { syncTag }, set: { setSync($0) })) {
              Text("Alone").tag(0)
              Text("Searching").tag(1)
              Text("Syncing").tag(2)
              Text("Up to date").tag(3)
            }
            Button("Replay onboarding") { store.leave() }
          }
        }
        }

        Section {
          Button("Leave board", role: .destructive) { confirmLeave = true }
            .confirmationDialog("Leave \(store.board?.name ?? "board")?", isPresented: $confirmLeave, titleVisibility: .visible) {
              Button("Leave and delete posts on this phone", role: .destructive) { store.leave() }
            } message: {
              Text("Posts you made stay on the board on other phones")
            }
        }
      }
      .navigationTitle("You")
    }
  }

  private var syncTag: Int {
    switch store.sync {
    case .alone: 0
    case .searching: 1
    case .syncing: 2
    case .upToDate: 3
    }
  }

  private func setSync(_ tag: Int) {
    store.preview([SyncState.alone, .searching, .syncing(0.45), .upToDate][tag])
  }
}
