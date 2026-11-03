import SwiftUI

// Quiet graphite chrome, one signal-orange accent, and two status colours
// that always mean the same thing: green is safe, water blue is help.
enum Palette {
  static let accent = Color("Accent")
  static let safe = Color(light: 0x15803D, dark: 0x4CC38A)
  static let help = Color(light: 0x1D5FA8, dark: 0x6AA9F0)
  static let missing = accent

  static let background = Color(light: 0xF6F6F4, dark: 0x0F0F10)
  static let card = Color(light: 0xFFFFFF, dark: 0x19191B)
  static let raised = Color(light: 0xEFEFEC, dark: 0x232325)
  static let hairline = Color.primary.opacity(0.08)
}

enum Space {
  static let xs: CGFloat = 4
  static let s: CGFloat = 8
  static let m: CGFloat = 12
  static let l: CGFloat = 16
  static let xl: CGFloat = 24
  static let xxl: CGFloat = 32
}

enum Radius {
  static let control: CGFloat = 10
  static let card: CGFloat = 20
  static let sheet: CGFloat = 28
}

extension Color {
  init(light: UInt32, dark: UInt32) {
    self.init(uiColor: UIColor { traits in
      UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
    })
  }
}

extension UIColor {
  convenience init(hex: UInt32) {
    self.init(
      red: CGFloat((hex >> 16) & 0xFF) / 255,
      green: CGFloat((hex >> 8) & 0xFF) / 255,
      blue: CGFloat(hex & 0xFF) / 255,
      alpha: 1
    )
  }
}

extension Animation {
  static let settle = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.4)
}
