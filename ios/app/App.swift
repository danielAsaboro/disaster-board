import SwiftUI

@main
struct WaterlineApp: App {
  @StateObject private var store = Store()
  @Environment(\.scenePhase) private var scenePhase

  var body: some Scene {
    WindowGroup {
      Root()
        .environmentObject(store)
        .tint(Palette.accent)
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .background { store.suspend() }
      if phase == .active { store.resume() }
    }
  }
}

struct Root: View {
  @EnvironmentObject var store: Store

  var body: some View {
    if store.onboarded {
      MainTabs().transition(.opacity)
    } else {
      OnboardingView().transition(.opacity)
    }
  }
}

struct MainTabs: View {
  @EnvironmentObject var store: Store
  @State private var tab = UserDefaults.standard.string(forKey: "tab") ?? "board"

  var body: some View {
    TabView(selection: $tab) {
      Tab("Board", systemImage: "person.2.fill", value: "board") { BoardView() }
        .badge(store.load == .loaded ? store.matches.count : 0)
      Tab("Help", systemImage: "hand.raised.fill", value: "help") { HelpView() }
      Tab("Nearby", systemImage: "antenna.radiowaves.left.and.right", value: "nearby") { NearbyView() }
      Tab("You", systemImage: "person.crop.circle", value: "you") { YouView() }
    }
    .tabViewStyle(.sidebarAdaptable)
    .tabBarMinimizeBehavior(.onScrollDown)
    .tabViewBottomAccessory { SyncPill() }
  }
}
