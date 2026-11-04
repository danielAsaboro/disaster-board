import BareKit
import Foundation

// The live P2P side: lib/board.js (Autobase + Hyperbee + Hyperswarm) running
// in a Bare worklet. One JSON message per line each way.
struct WirePost: Decodable {
  let id: String
  let type: String
  let status: String?
  let kind: String?
  let title: String?
  let name: String?
  let age: String?
  let place: String?
  let note: String?
  let contact: String?
  let by: String?
  let author: String
  let at: Double
  let updates: [WireUpdate]
  let waiting: Bool

  struct WireUpdate: Decodable {
    let status: String
    let note: String?
    let by: String?
    let at: Double
  }

  enum CodingKeys: String, CodingKey {
    case id, type, status, kind, title, name, age, place, note, contact, by, author, at, updates, waiting
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    type = try c.decode(String.self, forKey: .type)
    status = try c.decodeIfPresent(String.self, forKey: .status)
    kind = try c.decodeIfPresent(String.self, forKey: .kind)
    title = try c.decodeIfPresent(String.self, forKey: .title)
    name = try c.decodeIfPresent(String.self, forKey: .name)
    // Age arrives as a number or a string depending on who posted it.
    if let n = try? c.decodeIfPresent(Int.self, forKey: .age) { age = String(n) } else { age = try c.decodeIfPresent(String.self, forKey: .age) }
    place = try c.decodeIfPresent(String.self, forKey: .place)
    note = try c.decodeIfPresent(String.self, forKey: .note)
    contact = try c.decodeIfPresent(String.self, forKey: .contact)
    by = try c.decodeIfPresent(String.self, forKey: .by)
    author = try c.decode(String.self, forKey: .author)
    at = try c.decode(Double.self, forKey: .at)
    updates = (try? c.decode([WireUpdate].self, forKey: .updates)) ?? []
    waiting = (try? c.decode(Bool.self, forKey: .waiting)) ?? false
  }
}

struct WireState: Decodable {
  struct Meta: Decodable {
    let name: String
    let area: String?
  }

  let meta: Meta?
  let me: String
  let peers: [String]
  let outbox: Int
  let posts: [WirePost]
}

private struct Message: Decodable {
  let event: String
  let key: String?
  let message: String?
}

@MainActor
final class Backend {
  var onReady: ((String) -> Void)?
  var onState: ((WireState) -> Void)?
  var onError: ((String) -> Void)?

  private var worklet: Worklet?
  private var ipc: IPC?

  static func storage(for key: String?) -> URL {
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    return docs.appendingPathComponent("board-" + (key.map { String($0.prefix(16)) } ?? "own"))
  }

  func start(key: String?) {
    var args = ["--storage", Backend.storage(for: key).path]
    if let key { args += ["--key", key] }
    do {
      let worklet = try Worklet()
      try worklet.start(Bundle.main.path(forResource: "app", ofType: "bundle")!, arguments: args)
      let ipc = try IPC(worklet: worklet)
      self.worklet = worklet
      self.ipc = ipc
      read(ipc)
    } catch {
      onError?("\(error)")
    }
  }

  func stop() {
    ipc?.close()
    worklet?.terminate()
    ipc = nil
    worklet = nil
  }

  func send(_ msg: [String: Any]) {
    guard let ipc, var data = try? JSONSerialization.data(withJSONObject: msg) else { return }
    data.append(0x0A)
    Task { try? await ipc.write(data) }
  }

  func suspend() { worklet?.suspend() }
  func resume() { worklet?.resume() }

  private func read(_ ipc: IPC) {
    Task {
      var buffered = Data()
      for await chunk in ipc {
        buffered.append(chunk)
        while let newline = buffered.firstIndex(of: 0x0A) {
          let line = Data(buffered[buffered.startIndex..<newline])
          buffered = Data(buffered[buffered.index(after: newline)...])
          handle(line)
        }
      }
    }
  }

  private func handle(_ line: Data) {
    guard let msg = try? JSONDecoder().decode(Message.self, from: line) else { return }
    switch msg.event {
    case "ready": onReady?(msg.key ?? "")
    case "state":
      do { onState?(try JSONDecoder().decode(WireState.self, from: line)) } catch { onError?("Bad state: \(error)") }
    case "error": onError?(msg.message ?? "Unknown error")
    default: break
    }
  }
}
