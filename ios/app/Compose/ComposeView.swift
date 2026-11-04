import PhotosUI
import SwiftUI

enum ComposeKind: String, CaseIterable, Identifiable {
  case missing, safe, help
  var id: String { rawValue }
  var title: String {
    switch self {
    case .missing: "Missing"
    case .safe: "Safe"
    case .help: "Help"
    }
  }
}

struct ComposeView: View {
  @EnvironmentObject var store: Store
  @Environment(\.dismiss) private var dismiss

  @State var initial: ComposeKind
  @State private var name = ""
  @State private var age = ""
  @State private var place = ""
  @State private var note = ""
  @State private var contact = ""
  @State private var helpKind = HelpKind.shelter
  @State private var title = ""
  @State private var photo: PhotosPickerItem?
  @State private var photoImage: Image?
  @State private var photoData: Data?
  @State private var posted = false

  private var kind: ComposeKind { initial }
  private var valid: Bool { kind == .help ? !title.isEmpty && !place.isEmpty : !name.isEmpty && !place.isEmpty }

  var body: some View {
    NavigationStack {
      Group {
        if posted { PostedView(onDone: { dismiss() }) } else { form }
      }
      .navigationTitle(posted ? "" : "New post")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if !posted {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button("Post", role: .confirm) { post() }.disabled(!valid).tint(Palette.accent)
          }
        }
      }
    }
    .interactiveDismissDisabled(!name.isEmpty || !title.isEmpty)
  }

  private var form: some View {
    Form {
      Section {
        Picker("Type", selection: $initial) {
          ForEach(ComposeKind.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
      }

      if kind == .help {
        Section("What are you offering") {
          Picker("Kind", selection: $helpKind) {
            ForEach(HelpKind.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
          }
          TextField("Two canoes going out", text: $title).accessibilityIdentifier("helpTitle")
        }
        Section("Where") {
          TextField("Ajegunle jetty", text: $place).accessibilityIdentifier("helpPlace")
        }
      } else {
        Section {
          HStack(spacing: Space.l) {
            PhotosPicker(selection: $photo, matching: .images) {
              ZStack {
                Circle().fill(Palette.raised)
                if let photoImage {
                  photoImage.resizable().scaledToFill().clipShape(.circle)
                } else {
                  Image(systemName: "camera").font(.title3).foregroundStyle(.secondary)
                }
              }
              .frame(width: 64, height: 64)
            }
            .buttonStyle(.plain)
            VStack(spacing: 0) {
              TextField("Full name", text: $name).textContentType(.name).accessibilityIdentifier("name")
              Divider().padding(.vertical, Space.s)
              TextField("Age", text: $age).keyboardType(.numberPad)
            }
          }
        }
        Section(kind == .missing ? "Last seen" : "Where they are now") {
          TextField(kind == .missing ? "Ebute market, about 7am" : "Mile 12 relief camp", text: $place)
            .accessibilityIdentifier("place")
        }
      }

      Section("Details") {
        TextField(kind == .missing ? "Clothes, health needs, who they were with" : "Anything that helps", text: $note, axis: .vertical)
          .lineLimit(3...6)
      }
      Section("Phone number") {
        TextField("Optional", text: $contact).keyboardType(.phonePad)
      }
    }
    .onChange(of: photo) { _, item in
      Task {
        if let data = try? await item?.loadTransferable(type: Data.self), let ui = UIImage(data: data),
           let small = ui.boardJPEG() {
          photoImage = Image(uiImage: UIImage(data: small) ?? ui)
          photoData = small
        }
      }
    }
  }

  private func post() {
    let id = UUID().uuidString
    if kind == .help {
      store.post(help: HelpPoint(
        id: id, kind: helpKind, title: title, place: place, note: note,
        contact: contact.isEmpty ? nil : contact, status: .open, postedAt: .now, hops: []))
    } else {
      store.post(person: Person(
        id: id, name: name, age: Int(age), status: kind == .missing ? .missing : .safe, place: place,
        note: note, contact: contact.isEmpty ? nil : contact,
        postedBy: store.displayName.isEmpty ? "Neighbour" : store.displayName, postedAt: .now, hops: []),
        photo: photoData)
    }
    withAnimation(.settle) { posted = true }
  }
}

// After posting: be honest about where the post is.
struct PostedView: View {
  @EnvironmentObject var store: Store
  let onDone: () -> Void

  private var sent: Bool { store.outbox == 0 }

  var body: some View {
    VStack(spacing: Space.xl) {
      Spacer()
      ZStack {
        Circle().fill((sent ? Palette.safe : Palette.accent).opacity(0.12)).frame(width: 120, height: 120)
        Image(systemName: sent ? "checkmark" : "tray.and.arrow.up")
          .font(.system(size: 44, weight: .medium))
          .foregroundStyle(sent ? Palette.safe : Palette.accent)
          .contentTransition(.symbolEffect(.replace))
      }
      VStack(spacing: Space.s) {
        Text(sent ? "On the board" : "Saved on your phone").font(.title2.weight(.semibold))
        Text(sent
             ? "\(phones(store.peers.filter(\.connected).count)) nearby \(store.peers.filter(\.connected).count == 1 ? "has" : "have") it and will pass it on"
             : store.sync == .alone
               ? "No phones nearby. It goes out the moment you meet someone on the board"
               : "Sending to phones nearby")
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
          .frame(maxWidth: 320)
      }
      Spacer()
      Button(action: onDone) { Text("Done").frame(maxWidth: 480).frame(height: 32) }
        .buttonStyle(.glassProminent)
        .padding(Space.xl)
    }
    .animation(.settle, value: sent)
    .frame(maxWidth: .infinity)
  }
}

extension UIImage {
  // Small enough for every phone on the board to carry: 640px on the long
  // side, quality lowered until it fits the 256 KB the board accepts.
  func boardJPEG(limit: Int = 200 * 1024) -> Data? {
    let scale = min(1, 640 / max(size.width, size.height))
    let target = CGSize(width: size.width * scale, height: size.height * scale)
    // Scale 1, or the renderer multiplies by the screen's 3x and the photo triples.
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
      draw(in: CGRect(origin: .zero, size: target))
    }
    for quality in stride(from: 0.7, through: 0.2, by: -0.1) {
      if let data = resized.jpegData(compressionQuality: quality), data.count <= limit { return data }
    }
    return nil
  }
}
