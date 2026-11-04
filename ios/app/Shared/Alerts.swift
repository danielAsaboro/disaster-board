import Foundation
import UserNotifications

// Local alerts for new matches. The posts arrive over P2P, so the phone
// itself raises the alert: there is no push server to send one.
final class Alerts: NSObject, UNUserNotificationCenterDelegate {
  static let shared = Alerts()
  private let center = UNUserNotificationCenter.current()
  private let sentKey = "alertedMatches"

  override init() {
    super.init()
    center.delegate = self
  }

  func request() async -> Bool {
    (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
  }

  func allowed() async -> Bool {
    await center.notificationSettings().authorizationStatus == .authorized
  }

  // Alerts once per match, across launches.
  func notify(_ matches: [Match]) {
    var sent = Set(UserDefaults.standard.stringArray(forKey: sentKey) ?? [])
    for match in matches where !sent.contains(match.id) {
      sent.insert(match.id)
      let content = UNMutableNotificationContent()
      content.title = "\(match.missing.name) may be safe"
      content.body = "Reported safe at \(match.safe.place)"
      content.sound = .default
      center.add(UNNotificationRequest(identifier: match.id, content: content, trigger: nil))
    }
    UserDefaults.standard.set(Array(sent), forKey: sentKey)
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
    -> UNNotificationPresentationOptions
  {
    [.banner, .sound]
  }
}
