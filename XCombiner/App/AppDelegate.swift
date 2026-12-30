import AppKit
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    var onOpenSession: ((String) -> Void)?
    var onPermissionAction: ((String, String, String?) -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .badge, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo
        guard let sessionId = userInfo["sessionId"] as? String else { return }
        let requestId = userInfo["requestId"] as? String
        let action = response.actionIdentifier
        await handle(sessionId: sessionId, action: action, requestId: requestId)
    }

    private func handle(sessionId: String, action: String, requestId: String?) {
        if ActionNotificationPolicy.decision(for: action) != nil {
            onPermissionAction?(sessionId, action, requestId)
            return
        }
        guard action == UNNotificationDefaultActionIdentifier else { return }
        NSApp.activate(ignoringOtherApps: true)
        onOpenSession?(sessionId)
    }
}
