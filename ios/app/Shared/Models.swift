import Foundation
import SwiftUI

enum PersonStatus: String, CaseIterable, Identifiable {
  case missing, safe, found

  var id: String { rawValue }
  var title: String { rawValue.capitalized }
  var color: Color { self == .missing ? Palette.missing : Palette.safe }
  var symbol: String {
    switch self {
    case .missing: "questionmark.circle.fill"
    case .safe: "checkmark.circle.fill"
    case .found: "person.crop.circle.badge.checkmark"
    }
  }
}

enum HelpKind: String, CaseIterable, Identifiable {
  case shelter, food, water, medical, boat, transport, charging

  var id: String { rawValue }
  var title: String { rawValue.capitalized }
  var symbol: String {
    switch self {
    case .shelter: "house.fill"
    case .food: "fork.knife"
    case .water: "drop.fill"
    case .medical: "cross.case.fill"
    case .boat: "sailboat.fill"
    case .transport: "car.fill"
    case .charging: "bolt.batteryblock.fill"
    }
  }
}

enum HelpStatus: String {
  case open, full, closed

  var title: String {
    switch self {
    case .open: "Open"
    case .full: "Full"
    case .closed: "Closed"
    }
  }
}

// A phone that carried a post on its way to you. The last one is you.
struct Hop: Hashable {
  let name: String
  let at: Date
}

struct Update: Identifiable, Hashable {
  let id = UUID()
  let status: PersonStatus
  let note: String
  let by: String
  let at: Date
}

struct Person: Identifiable, Hashable {
  let id: String
  var name: String
  var age: Int?
  var status: PersonStatus
  var place: String
  var note: String
  var contact: String?
  var postedBy: String
  var postedAt: Date
  var hops: [Hop]
  var updates: [Update] = []
  var mine = false
  var waiting = false
  // `<drive key>/<hash>.jpg` in the poster's Hyperdrive.
  var photo: String? = nil

  var initials: String {
    name.split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined()
  }
}

struct HelpPoint: Identifiable, Hashable {
  let id: String
  var kind: HelpKind
  var title: String
  var place: String
  var note: String
  var contact: String?
  var status: HelpStatus
  var postedAt: Date
  var hops: [Hop]
  var mine = false
  var waiting = false
}

struct Match: Identifiable, Hashable {
  var id: String { missing.id + safe.id }
  let missing: Person
  let safe: Person
}

struct Peer: Identifiable, Hashable {
  let id: String
  let name: String
  let lastSeen: Date
  let postsShared: Int
  let connected: Bool
}
