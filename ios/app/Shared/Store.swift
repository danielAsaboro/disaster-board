import Foundation
import SwiftUI
import UIKit

enum SyncState: Equatable {
  case alone          // no phones nearby, posts wait in the outbox
  case searching      // looking for phones on the board
  case syncing(Double)
  case upToDate
}

enum LoadState: String {
  case loading, loaded, empty, failed
}

struct Board: Hashable {
  var name: String
  var area: String
  var key: String
  var createdAt: Date
}

// The app's state. Live by default: lib/board.js in a Bare worklet, synced
// with other phones over Hyperswarm. `-mock YES` (and the UI tests) swap in
// the demo data so every screen can be exercised without peers.
@MainActor
final class Store: ObservableObject {
  @AppStorage("onboarded") var onboarded = false
  @AppStorage("displayName") var displayName = ""
  @AppStorage("boardKey") private var savedKey = ""

  @Published var board: Board?
  @Published var people: [Person] = []
  @Published var help: [HelpPoint] = []
  @Published var peers: [Peer] = []
  @Published var sync: SyncState = .searching
  @Published var load: LoadState = .loading
  @Published var outbox = 0
  @Published var dismissedMatches: Set<String> = []
  @Published var error: String?

  let mock: Bool
  private let backend = Backend()
  private var me = ""
  private var startedAt = Date.now
  private var seen: [String: Peer] = [:]
  private var ready: CheckedContinuation<Void, Never>?
  private var started = false
  private var autoposted = false

  init() {
    let d = UserDefaults.standard
    mock = d.bool(forKey: "mock") || d.string(forKey: "previewLoad") != nil || d.string(forKey: "previewSync") != nil
    backend.onReady = { [weak self] key in self?.didStart(key: key) }
    backend.onState = { [weak self] state in self?.apply(state) }
    backend.onError = { [weak self] message in self?.error = message }
    if onboarded {
      if mock { board = .demo } else { open(key: savedKey.isEmpty ? nil : savedKey) }
    }
    Task { await connect() }
  }

  var matches: [Match] {
    let missing = people.filter { $0.status == .missing }
    let safe = people.filter { $0.status == .safe }
    return missing.flatMap { m in
      safe.filter { normalize($0.name) == normalize(m.name) }.map { Match(missing: m, safe: $0) }
    }
    .filter { !dismissedMatches.contains($0.id) }
  }

  func count(_ status: PersonStatus) -> Int { people.filter { $0.status == status }.count }

  func connect() async {
    guard mock else {
      // Live: a failed board gets a fresh worklet; otherwise state streams in.
      if load == .failed, onboarded {
        backend.stop()
        open(key: savedKey.isEmpty ? nil : savedKey)
      }
      return
    }
    load = .loading
    sync = .searching
    try? await Task.sleep(for: .seconds(1.2))
    withAnimation(.settle) { sync = .syncing(0.2) }
    try? await Task.sleep(for: .seconds(0.6))
    withAnimation(.settle) {
      people = Person.demo
      help = HelpPoint.demo
      peers = Peer.demo
      load = .loaded
      sync = .syncing(0.7)
    }
    try? await Task.sleep(for: .seconds(0.8))
    withAnimation(.settle) { sync = .upToDate }
    #if DEBUG
    applyLaunchPreview()
    #endif
  }

  #if DEBUG
  // `-previewLoad empty` or `-previewSync alone` on launch jumps straight to a state.
  private func applyLaunchPreview() {
    let d = UserDefaults.standard
    if let load = d.string(forKey: "previewLoad").flatMap(LoadState.init) { preview(load) }
    switch d.string(forKey: "previewSync") {
    case "alone": preview(SyncState.alone)
    case "searching": preview(SyncState.searching)
    case "syncing": preview(SyncState.syncing(0.45))
    default: break
    }
  }
  #endif

  func startBoard(name: String, area: String) {
    guard !mock else {
      board = Board(name: name, area: area, key: Board.demo.key, createdAt: .now)
      return
    }
    board = Board(name: name, area: area, key: "", createdAt: .now)
    savedKey = ""
    open(key: nil)
    Task {
      await waitUntilReady()
      backend.send(["cmd": "start", "name": name, "area": area])
    }
  }

  func join(key: String) async throws {
    guard key.count == 64, key.allSatisfy(\.isHexDigit) else {
      try? await Task.sleep(for: .seconds(0.4))
      throw JoinError.badKey
    }
    guard !mock else {
      try? await Task.sleep(for: .seconds(1.4))
      board = .demo
      return
    }
    let key = key.lowercased()
    savedKey = key
    board = Board(name: "Board", area: "", key: key, createdAt: .now)
    open(key: key)
    await waitUntilReady()
  }

  func finishOnboarding() {
    withAnimation(.settle) { onboarded = true }
    Task { await connect() }
  }

  func post(person: Person, photo: Data? = nil) {
    guard !mock else { return mockPost(person: person) }
    var op: [String: Any] = ["type": "person", "status": person.status.rawValue, "name": person.name, "place": person.place, "by": name]
    if let age = person.age { op["age"] = String(age) }
    if !person.note.isEmpty { op["note"] = person.note }
    if let contact = person.contact { op["contact"] = contact }
    guard let photo else { return backend.send(["cmd": "post", "op": op]) }
    Task {
      // The photo goes into our Hyperdrive first; the post carries its reference.
      if let ref = try? await backend.request(["cmd": "addPhoto", "data": photo.base64EncodedString()]) {
        op["photo"] = ref
      }
      backend.send(["cmd": "post", "op": op])
    }
  }

  func post(help point: HelpPoint) {
    guard !mock else { return mockPost(help: point) }
    var op: [String: Any] = ["type": "help", "kind": point.kind.rawValue, "title": point.title, "place": point.place, "by": name]
    if !point.note.isEmpty { op["note"] = point.note }
    if let contact = point.contact { op["contact"] = contact }
    backend.send(["cmd": "post", "op": op])
  }

  func update(_ person: Person, to status: PersonStatus, note: String) {
    guard !mock else { return mockUpdate(person, to: status, note: note) }
    backend.send(["cmd": "update", "ref": person.id, "status": status.rawValue, "note": note, "by": name])
  }

  func confirm(_ match: Match) {
    update(match.missing, to: .found, note: "Reported safe at \(match.safe.place)")
  }

  func dismiss(_ match: Match) {
    withAnimation(.settle) { _ = dismissedMatches.insert(match.id) }
  }

  func leave() {
    if !mock {
      backend.stop()
      try? FileManager.default.removeItem(at: Backend.storage(for: savedKey.isEmpty ? nil : savedKey))
      savedKey = ""
    }
    withAnimation(.settle) {
      onboarded = false
      board = nil
      people = []
      help = []
      peers = []
      outbox = 0
    }
  }

  // Read from the local drive when we hold it, otherwise fetched sparsely
  // from whichever connected phone does.
  func photo(_ ref: String) async -> UIImage? {
    guard !mock, let b64 = try? await backend.request(["cmd": "photo", "ref": ref]),
          let data = Data(base64Encoded: b64) else { return nil }
    return UIImage(data: data)
  }

  func requestAlerts() async -> Bool { mock ? true : await Alerts.shared.request() }
  func alertsAllowed() async -> Bool { mock ? false : await Alerts.shared.allowed() }

  func suspend() { backend.suspend() }
  func resume() { backend.resume() }

  // Preview helpers so every state can be looked at on a real device.
  func preview(_ state: LoadState) {
    withAnimation(.settle) {
      load = state
      if state == .empty { people = []; help = [] }
      if state == .loaded { people = Person.demo; help = HelpPoint.demo }
    }
  }

  func preview(_ state: SyncState) {
    withAnimation(.settle) {
      sync = state
      peers = state == .alone ? [] : Peer.demo
    }
  }

  // MARK: Live

  private func open(key: String?) {
    load = .loading
    sync = .searching
    startedAt = .now
    seen = [:]
    started = false
    backend.start(key: key)
  }

  private func waitUntilReady() async {
    if started { return }
    await withCheckedContinuation { ready = $0 }
  }

  private func didStart(key: String) {
    if var b = board { b.key = key; board = b } else { board = Board(name: "Board", area: "", key: key, createdAt: .now) }
    started = true
    ready?.resume()
    ready = nil
  }

  private func apply(_ state: WireState) {
    me = state.me
    #if DEBUG
    // `-autopost "Name"` posts once after the first sync: a device check
    // where no test runner can be installed.
    if let name = UserDefaults.standard.string(forKey: "autopost"), !state.peers.isEmpty, !autoposted {
      autoposted = true
      // `-autophoto /path.jpg` attaches a photo, run through the same path as the picker.
      let photo = UserDefaults.standard.string(forKey: "autophoto")
        .flatMap { UIImage(contentsOfFile: $0) }?.boardJPEG()
      post(person: Person(id: "", name: name, status: .missing, place: "Posted from \(UIDevice.current.name)", note: "",
                          postedBy: self.name, postedAt: .now, hops: []), photo: photo)
    }
    #endif
    let now = Date.now

    for id in state.peers {
      seen[id] = Peer(id: id, name: "Phone " + id.prefix(6), lastSeen: now, postsShared: 0, connected: true)
    }
    for (id, p) in seen where !state.peers.contains(id) && p.connected {
      seen[id] = Peer(id: id, name: p.name, lastSeen: p.lastSeen, postsShared: 0, connected: false)
    }

    withAnimation(.settle) {
      if let meta = state.meta, var b = board {
        b.name = meta.name
        b.area = meta.area ?? ""
        board = b
      }
      people = state.posts.filter { $0.type == "person" }.compactMap(person)
      help = state.posts.filter { $0.type == "help" }.compactMap(helpPoint)
      peers = seen.values.sorted { $0.lastSeen > $1.lastSeen }
      outbox = state.outbox
      load = state.posts.isEmpty ? .empty : .loaded
      Alerts.shared.notify(matches)
      if !state.peers.isEmpty {
        sync = .upToDate
      } else {
        sync = now.timeIntervalSince(startedAt) < 15 ? .searching : .alone
      }
    }
  }

  private func hops(_ w: WirePost) -> [Hop] {
    let at = Date(timeIntervalSince1970: w.at / 1000)
    if w.author == me { return [Hop(name: "You", at: at)] }
    return [Hop(name: w.by ?? "Neighbour", at: at), Hop(name: "You", at: at)]
  }

  private func person(_ w: WirePost) -> Person? {
    guard let name = w.name, let status = w.status.flatMap(PersonStatus.init) else { return nil }
    return Person(
      id: w.id, name: name, age: w.age.flatMap(Int.init), status: status, place: w.place ?? "",
      note: w.note ?? "", contact: w.contact, postedBy: w.author == me ? "You" : (w.by ?? "Neighbour"),
      postedAt: Date(timeIntervalSince1970: w.at / 1000), hops: hops(w),
      updates: w.updates.compactMap { u in
        PersonStatus(rawValue: u.status).map {
          Update(status: $0, note: u.note ?? "", by: u.by ?? "Neighbour", at: Date(timeIntervalSince1970: u.at / 1000))
        }
      },
      mine: w.author == me, waiting: w.waiting, photo: w.photo)
  }

  private func helpPoint(_ w: WirePost) -> HelpPoint? {
    guard let kind = w.kind.flatMap(HelpKind.init) else { return nil }
    return HelpPoint(
      id: w.id, kind: kind, title: w.title ?? kind.title, place: w.place ?? "", note: w.note ?? "",
      contact: w.contact, status: w.status.flatMap(HelpStatus.init) ?? .open,
      postedAt: Date(timeIntervalSince1970: w.at / 1000), hops: hops(w), mine: w.author == me, waiting: w.waiting)
  }

  // MARK: Mock

  private func mockPost(person: Person) {
    var p = person
    p.mine = true
    p.hops = [Hop(name: "You", at: .now)]
    withAnimation(.settle) {
      people.insert(p, at: 0)
      outbox += 1
    }
    deliver()
  }

  private func mockPost(help point: HelpPoint) {
    var h = point
    h.mine = true
    h.hops = [Hop(name: "You", at: .now)]
    withAnimation(.settle) {
      help.insert(h, at: 0)
      outbox += 1
    }
    deliver()
  }

  private func mockUpdate(_ person: Person, to status: PersonStatus, note: String) {
    guard let i = people.firstIndex(where: { $0.id == person.id }) else { return }
    withAnimation(.settle) {
      people[i].updates.append(Update(status: status, note: note, by: name, at: .now))
      people[i].status = status
      outbox += 1
    }
    deliver()
  }

  private var name: String { displayName.isEmpty ? "Neighbour" : displayName }

  private func deliver() {
    guard sync != .alone else { return }
    Task {
      try? await Task.sleep(for: .seconds(2))
      withAnimation(.settle) { outbox = max(0, outbox - 1) }
    }
  }

  private func normalize(_ name: String) -> String {
    name.lowercased().split(separator: " ").sorted().joined(separator: " ")
  }
}

enum JoinError: LocalizedError {
  case badKey

  var errorDescription: String? { "That isn't a board key. Scan the code again or paste the full key" }
}

extension Board {
  static let demo = Board(
    name: "Ikorodu flood",
    area: "Ikorodu, Lagos",
    key: "c0b3f0bc82f98b17deee97e6b3fa26dfe97e04ae9a080279dcb5c69b9f82ed66",
    createdAt: .now.addingTimeInterval(-60 * 60 * 30)
  )
}

private func ago(_ minutes: Double) -> Date { .now.addingTimeInterval(-minutes * 60) }

extension Person {
  static let demo: [Person] = [
    Person(
      id: "p1", name: "Ada Obi", age: 9, status: .missing, place: "Ebute market, Ikorodu",
      note: "Yellow school uniform, braided hair. Was with her aunt before the water came up",
      contact: "0803 412 5590", postedBy: "Ngozi Obi", postedAt: ago(42),
      hops: [Hop(name: "Ngozi", at: ago(42)), Hop(name: "Pastor Femi", at: ago(30)), Hop(name: "You", at: ago(12))]),
    Person(
      id: "p2", name: "Obi Ada", status: .safe, place: "Mile 12 relief camp",
      note: "Girl about 9, says her mother is Ngozi. With the Red Cross desk",
      postedBy: "Red Cross desk", postedAt: ago(18),
      hops: [Hop(name: "Red Cross", at: ago(18)), Hop(name: "Boat 3", at: ago(9)), Hop(name: "You", at: ago(4))]),
    Person(
      id: "p3", name: "Tunde Bakare", age: 67, status: .missing, place: "Odogunyan, near the bridge",
      note: "Walks with a stick. Diabetic, needs insulin",
      contact: "0812 908 1172", postedBy: "Bisi Bakare", postedAt: ago(95),
      hops: [Hop(name: "Bisi", at: ago(95)), Hop(name: "You", at: ago(60))]),
    Person(
      id: "p4", name: "Kemi Adeyemi", age: 31, status: .found, place: "Igbogbo",
      note: "Last heard from at 6am, phone off since",
      postedBy: "Segun A.", postedAt: ago(320),
      hops: [Hop(name: "Segun", at: ago(320)), Hop(name: "You", at: ago(200))],
      updates: [Update(status: .found, note: "On a boat to Mile 12. Unhurt", by: "Boat 3", at: ago(150))]),
    Person(
      id: "p5", name: "Chidi Okafor", age: 24, status: .safe, place: "St. Paul's school, Ikorodu",
      note: "Sleeping in the hall. Tell my brother Emeka",
      postedBy: "Chidi Okafor", postedAt: ago(70),
      hops: [Hop(name: "Chidi", at: ago(70)), Hop(name: "Pastor Femi", at: ago(50)), Hop(name: "You", at: ago(30))]),
    Person(
      id: "p6", name: "Mama Iyabo Lawal", age: 72, status: .missing, place: "Agric, Ikorodu",
      note: "Lives alone in the blue bungalow by the mosque",
      contact: "0705 233 8841", postedBy: "Neighbour", postedAt: ago(130),
      hops: [Hop(name: "Neighbour", at: ago(130)), Hop(name: "Boat 3", at: ago(80)), Hop(name: "You", at: ago(55))]),
  ]
}

extension HelpPoint {
  static let demo: [HelpPoint] = [
    HelpPoint(
      id: "h1", kind: .boat, title: "Two canoes going out", place: "Ajegunle jetty",
      note: "Leaving every hour until dark. Children and elderly first", contact: "0803 551 2093",
      status: .open, postedAt: ago(25), hops: [Hop(name: "Boat 3", at: ago(25)), Hop(name: "You", at: ago(10))]),
    HelpPoint(
      id: "h2", kind: .shelter, title: "St. Paul's school hall", place: "Ayangburen Road",
      note: "Space for about 40 more. Bring a mat if you can",
      status: .open, postedAt: ago(80), hops: [Hop(name: "Pastor Femi", at: ago(80)), Hop(name: "You", at: ago(40))]),
    HelpPoint(
      id: "h3", kind: .medical, title: "Red Cross first aid", place: "Mile 12 relief camp",
      note: "Insulin, wound care, ORS. Nurse on duty until 10pm", contact: "0809 300 0144",
      status: .open, postedAt: ago(60), hops: [Hop(name: "Red Cross", at: ago(60)), Hop(name: "You", at: ago(20))]),
    HelpPoint(
      id: "h4", kind: .water, title: "Clean water tanker", place: "Ikorodu garage",
      note: "Bring containers", status: .open, postedAt: ago(140),
      hops: [Hop(name: "Segun", at: ago(140)), Hop(name: "You", at: ago(90))]),
    HelpPoint(
      id: "h5", kind: .charging, title: "Generator, phones only", place: "Mobil filling station, Lagos Road",
      note: "Free until fuel runs out", status: .full, postedAt: ago(45),
      hops: [Hop(name: "Chidi", at: ago(45)), Hop(name: "You", at: ago(15))]),
    HelpPoint(
      id: "h6", kind: .food, title: "Hot meals", place: "Central mosque, Ikorodu",
      note: "Rice and stew at 1pm and 7pm", status: .closed, postedAt: ago(400),
      hops: [Hop(name: "Neighbour", at: ago(400)), Hop(name: "You", at: ago(300))]),
  ]
}

extension Peer {
  static let demo: [Peer] = [
    Peer(id: "a", name: "Boat 3", lastSeen: .now, postsShared: 14, connected: true),
    Peer(id: "b", name: "Pastor Femi", lastSeen: .now, postsShared: 9, connected: true),
    Peer(id: "c", name: "Red Cross desk", lastSeen: ago(22), postsShared: 31, connected: false),
    Peer(id: "d", name: "Ngozi", lastSeen: ago(48), postsShared: 3, connected: false),
  ]
}
