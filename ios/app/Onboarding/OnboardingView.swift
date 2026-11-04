import CoreImage.CIFilterBuiltins
import SwiftUI
import VisionKit

enum OnboardingStep: Hashable {
  case join, start, share, you
}

struct OnboardingView: View {
  @EnvironmentObject var store: Store
  @State private var path: [OnboardingStep] = []

  var body: some View {
    NavigationStack(path: $path) {
      WelcomeView(path: $path)
        .navigationDestination(for: OnboardingStep.self) { step in
          switch step {
          case .join: JoinView(path: $path)
          case .start: StartView(path: $path)
          case .share: ShareBoardView { path.append(.you) }
          case .you: YouSetupView()
          }
        }
    }
    .tint(Palette.accent)
  }
}

struct WelcomeView: View {
  @Binding var path: [OnboardingStep]

  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .bottom) {
        FloodScene().ignoresSafeArea()

        VStack(alignment: .leading, spacing: Space.xl) {
          VStack(alignment: .leading, spacing: Space.m) {
            Text("Find your people after a flood")
              .font(.system(size: geo.size.width > 600 ? 48 : 34, weight: .semibold))
              .fixedSize(horizontal: false, vertical: true)
            Text("Post who is missing, who is safe and where help is. No signal needed: posts travel from phone to phone.")
              .font(.body)
              .foregroundStyle(.white.opacity(0.8))
          }
          GlassEffectContainer(spacing: Space.m) {
            VStack(spacing: Space.m) {
              Button { path.append(.join) } label: {
                Text("Join a board").frame(maxWidth: .infinity).frame(height: 32)
              }
              .buttonStyle(.glassProminent)
              .tint(Palette.accent)
              Button { path.append(.start) } label: {
                Text("Start a new board").frame(maxWidth: .infinity).frame(height: 32)
              }
              .buttonStyle(.glass)
            }
          }
        }
        .foregroundStyle(.white)
        .padding(Space.xl)
        .padding(.bottom, Space.l)
        .frame(maxWidth: 520, alignment: .leading)
      }
      .overlay(alignment: .topLeading) {
        Wordmark().foregroundStyle(.white).environment(\.colorScheme, .dark).padding(Space.xl)
      }
    }
    .toolbarVisibility(.hidden, for: .navigationBar)
  }
}

struct JoinView: View {
  @EnvironmentObject var store: Store
  @Binding var path: [OnboardingStep]
  @State private var key = ""
  @State private var joining = false
  @State private var error: String?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Space.xl) {
        ScanFrame { scanned in
          guard !joining, key != scanned else { return }
          key = scanned
          Task { await join() }
        }

        VStack(alignment: .leading, spacing: Space.s) {
          Text("Board key").font(.subheadline.weight(.medium))
          HStack {
            TextField("64 characters", text: $key, axis: .vertical)
              .accessibilityIdentifier("boardKey")
              .font(.body.monospaced())
              .autocorrectionDisabled()
              .textInputAutocapitalization(.never)
            // The system paste button reads the clipboard without a permission prompt.
            PasteButton(payloadType: String.self) { strings in
              if let first = strings.first { key = first }
            }
            .labelStyle(.titleOnly)
            .buttonBorderShape(.capsule)
          }
          .padding(Space.m)
          .background(Palette.raised, in: .rect(cornerRadius: Radius.control))
          if let error {
            Label(error, systemImage: "exclamationmark.triangle.fill")
              .font(.subheadline)
              .foregroundStyle(.red)
              .transition(.opacity)
          }
        }
      }
      .padding(Space.xl)
      .frame(maxWidth: 560)
      .frame(maxWidth: .infinity)
    }
    .navigationTitle("Join a board")
    .safeAreaInset(edge: .bottom) {
      Button {
        Task { await join() }
      } label: {
        HStack(spacing: Space.s) {
          if joining { ProgressView().tint(.white) }
          Text(joining ? "Finding the board" : "Join")
        }
        .frame(maxWidth: 480).frame(height: 32)
      }
      .buttonStyle(.glassProminent)
      .disabled(key.isEmpty || joining)
      .padding(Space.xl)
    }
  }

  private func join() async {
    withAnimation(.settle) { joining = true; error = nil }
    do {
      try await store.join(key: key.trimmingCharacters(in: .whitespacesAndNewlines))
      path.append(.you)
    } catch {
      withAnimation(.settle) { self.error = error.localizedDescription }
    }
    withAnimation(.settle) { joining = false }
  }
}

// Camera stand-in for the UI pass. Corners mark where the code goes.
// Live camera scanner where the device has one; the frame alone elsewhere
// (the simulator), where pasting the key is the way in.
struct ScanFrame: View {
  var onScan: (String) -> Void = { _ in }

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: Radius.card).fill(Color.black.opacity(0.85))
      if DataScannerViewController.isSupported {
        QRScanner(onScan: onScan).clipShape(.rect(cornerRadius: Radius.card))
      } else {
        Image(systemName: "qrcode.viewfinder")
          .font(.system(size: 64, weight: .ultraLight))
          .foregroundStyle(.white.opacity(0.5))
      }
      Corners().stroke(Palette.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
        .padding(Space.xxl)
    }
    .aspectRatio(1, contentMode: .fit)
    .frame(maxWidth: 360)
    .frame(maxWidth: .infinity)
  }
}

struct QRScanner: UIViewControllerRepresentable {
  let onScan: (String) -> Void

  func makeUIViewController(context: Context) -> DataScannerViewController {
    let scanner = DataScannerViewController(
      recognizedDataTypes: [.barcode(symbologies: [.qr])], qualityLevel: .fast,
      isHighlightingEnabled: false)
    scanner.delegate = context.coordinator
    try? scanner.startScanning()
    return scanner
  }

  func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {}

  static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
    scanner.stopScanning()
  }

  func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan) }

  final class Coordinator: NSObject, DataScannerViewControllerDelegate {
    let onScan: (String) -> Void
    init(onScan: @escaping (String) -> Void) { self.onScan = onScan }

    func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
      for case .barcode(let code) in items {
        guard let key = code.payloadStringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              key.count == 64, key.allSatisfy(\.isHexDigit) else { continue }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onScan(key.lowercased())
        return
      }
    }
  }
}

struct Corners: Shape {
  func path(in r: CGRect) -> Path {
    let l = min(r.width, r.height) * 0.16
    var p = Path()
    for (corner, dx, dy) in [(CGPoint(x: r.minX, y: r.minY), 1.0, 1.0), (CGPoint(x: r.maxX, y: r.minY), -1.0, 1.0),
                             (CGPoint(x: r.minX, y: r.maxY), 1.0, -1.0), (CGPoint(x: r.maxX, y: r.maxY), -1.0, -1.0)] {
      p.move(to: CGPoint(x: corner.x, y: corner.y + dy * l))
      p.addLine(to: corner)
      p.addLine(to: CGPoint(x: corner.x + dx * l, y: corner.y))
    }
    return p
  }
}

struct StartView: View {
  @EnvironmentObject var store: Store
  @Binding var path: [OnboardingStep]
  @State private var name = ""
  @State private var area = ""

  var body: some View {
    Form {
      Section {
        TextField("Ikorodu flood", text: $name).accessibilityIdentifier("boardName")
      } header: {
        Text("Board name")
      } footer: {
        Text("Everyone who joins sees this name")
      }
      Section("Area") {
        TextField("Ikorodu, Lagos", text: $area)
      }
    }
    .navigationTitle("Start a board")
    .safeAreaInset(edge: .bottom) {
      Button {
        store.startBoard(name: name, area: area)
        path.append(.share)
      } label: {
        Text("Create board").frame(maxWidth: 480).frame(height: 32)
      }
      .buttonStyle(.glassProminent)
      .disabled(name.isEmpty)
      .padding(Space.xl)
    }
  }
}

struct ShareBoardView: View {
  @EnvironmentObject var store: Store
  var onContinue: (() -> Void)?

  var body: some View {
    ScrollView {
      VStack(spacing: Space.xl) {
        if let board = store.board {
          VStack(spacing: Space.xs) {
            Text(board.name).font(.title2.weight(.semibold))
            Text(board.area).foregroundStyle(.secondary)
          }
          Group {
            if board.key.isEmpty { ProgressView() } else { QRCode(text: board.key) }
          }
            .frame(width: 240, height: 240)
            .padding(Space.xl)
            .background(.white, in: .rect(cornerRadius: Radius.sheet))
            .overlay(alignment: .center) {
              LogoMark(size: 44, ink: .black).padding(6).background(.white, in: .rect(cornerRadius: 10))
            }
          HStack(spacing: Space.m) {
            Button("Copy key", systemImage: "doc.on.doc") { UIPasteboard.general.string = board.key }
            ShareLink(item: board.key) { Label("Share", systemImage: "square.and.arrow.up") }
          }
          .buttonStyle(.glass)
        }
      }
      .padding(Space.xl)
      .frame(maxWidth: .infinity)
    }
    .navigationTitle("Share the board")
    .navigationBarTitleDisplayMode(.inline)
    .safeAreaInset(edge: .bottom) {
      if let onContinue {
        Button(action: onContinue) { Text("Continue").frame(maxWidth: 480).frame(height: 32) }
          .buttonStyle(.glassProminent)
          .padding(Space.xl)
      }
    }
  }
}

struct QRCode: View {
  let text: String

  var body: some View {
    if let image = make() {
      Image(uiImage: image).interpolation(.none).resizable().scaledToFit()
    }
  }

  private func make() -> UIImage? {
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(text.utf8)
    filter.correctionLevel = "H"
    guard let out = filter.outputImage,
          let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
    return UIImage(cgImage: cg)
  }
}

struct YouSetupView: View {
  @EnvironmentObject var store: Store
  @State private var alerts = false

  var body: some View {
    Form {
      Section("Name on your posts") {
        TextField("Neighbour", text: $store.displayName)
          .textContentType(.name)
      }

      Section {
        PermissionRow(symbol: "bell.badge", title: "Alert me when someone is found", granted: $alerts) {
          alerts = await store.requestAlerts()
        }
      }
    }
    .navigationTitle("Before you start")
    .task { alerts = await store.alertsAllowed() }
    .safeAreaInset(edge: .bottom) {
      Button { store.finishOnboarding() } label: {
        Text("Open the board").frame(maxWidth: 480).frame(height: 32)
      }
      .buttonStyle(.glassProminent)
      .padding(Space.xl)
    }
  }
}

struct PermissionRow: View {
  let symbol: String
  let title: String
  @Binding var granted: Bool
  let request: () async -> Void

  var body: some View {
    HStack(spacing: Space.m) {
      Image(systemName: symbol)
        .font(.title3)
        .foregroundStyle(Palette.accent)
        .frame(width: 32)
      Text(title)
      Spacer()
      if granted {
        Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.safe).font(.title3)
          .transition(.scale.combined(with: .opacity))
      } else {
        Button("Allow") { Task { await request() } }
          .buttonStyle(.bordered)
      }
    }
    .padding(.vertical, Space.xs)
    .animation(.settle, value: granted)
  }
}
