import BareKit
import Foundation

struct Update: Decodable, Hashable {
  let status: String
  let note: String?
}

struct Post: Decodable, Identifiable, Hashable {
  let id: String
  let type: String
  let status: String?
  let kind: String?
  let name: String?
  let place: String?
  let note: String?
  let at: Double
  let updates: [Update]
}

struct Match: Decodable, Hashable {
  let missing: String
  let safe: String
}

private struct Message: Decodable {
  let event: String
  let key: String?
  let peers: Int?
  let posts: [Post]?
  let matches: [Match]?
  let message: String?
}

// Owns the Bare worklet (lib/board.js on its own thread) and mirrors its
// state. Each line on the IPC is one JSON message.
@MainActor
final class BoardModel: ObservableObject {
  @Published var key: String?
  @Published var peers = 0
  @Published var posts: [Post] = []
  @Published var matches: [Match] = []
  @Published var error: String?

  private var worklet: Worklet?
  private var ipc: IPC?

  var started: Bool { worklet != nil }

  func start(joining joinKey: String?) {
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let dir = docs.appendingPathComponent("board-" + (joinKey.map { String($0.prefix(16)) } ?? "own"))
    var args = ["--storage", dir.path]
    if let joinKey { args += ["--key", joinKey] }

    do {
      let worklet = try Worklet()
      try worklet.start(Bundle.main.path(forResource: "app", ofType: "bundle")!, arguments: args)
      let ipc = try IPC(worklet: worklet)
      self.worklet = worklet
      self.ipc = ipc
      UserDefaults.standard.set(joinKey ?? "", forKey: "board")
      read(ipc)
    } catch {
      self.error = "\(error)"
    }
  }

  func post(_ op: [String: String]) { send(["cmd": "post", "op": op]) }

  func markFound(_ id: String) { send(["cmd": "update", "ref": id, "status": "found"]) }

  func suspend() { worklet?.suspend() }
  func resume() { worklet?.resume() }

  private func send(_ msg: [String: Any]) {
    guard let ipc, var data = try? JSONSerialization.data(withJSONObject: msg) else { return }
    data.append(0x0A)
    Task { try? await ipc.write(data) }
  }

  private func read(_ ipc: IPC) {
    Task {
      var buffered = Data()
      for await chunk in ipc {
        buffered.append(chunk)
        while let newline = buffered.firstIndex(of: 0x0A) {
          let line = buffered[buffered.startIndex..<newline]
          buffered = Data(buffered[buffered.index(after: newline)...])
          if let msg = try? JSONDecoder().decode(Message.self, from: line) { apply(msg) }
        }
      }
    }
  }

  private func apply(_ msg: Message) {
    switch msg.event {
    case "ready": key = msg.key
    case "state":
      peers = msg.peers ?? 0
      posts = msg.posts ?? []
      matches = msg.matches ?? []
    case "error": error = msg.message
    default: break
    }
  }
}
