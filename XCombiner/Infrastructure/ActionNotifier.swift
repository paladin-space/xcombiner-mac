import AppKit
import Foundation
import OSLog
import UserNotifications

@MainActor
final class ActionNotifier {
    private let logger = Logger(subsystem: "app.xcombiner.macos", category: "notifications")
    private var postedIds: Set<String> = []
    private var lastItems: [ActionNotificationItem] = []
    private var lastEnabled = true
    private var lastSelectedSessionId: String?
    private var lastVisibleSessionIds: Set<String> = []
    private var observers: [NSObjectProtocol] = []

    func prepare() async {
        registerCategories()
        observeAppActivation()
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            if !granted {
                logger.error("Notification permission was denied.")
            }
        } catch {
            logger.error("Notification permission could not be requested: \(error.localizedDescription, privacy: .public)")
        }
    }

    func requestAuthorizationIfNeeded() async {
        await prepare()
    }

    func sync(
        items: [ActionNotificationItem],
        enabled: Bool,
        selectedSessionId: String?,
        visibleSessionIds: Set<String> = []
    ) {
        lastItems = items
        lastEnabled = enabled
        lastSelectedSessionId = selectedSessionId
        lastVisibleSessionIds = visibleSessionIds

        let currentIds = Set(items.map(\.sessionId))
        let stale = postedIds.subtracting(currentIds)
        if !stale.isEmpty {
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: Array(stale))
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: Array(stale))
        }
        postedIds.formIntersection(currentIds)
        updateBadge(count: enabled ? items.count : 0)

        let appActive = NSApp.isActive
        for item in items {
            let shouldNotify = ActionNotificationPolicy.shouldNotify(
                enabled: enabled,
                appActive: appActive,
                selectedSessionId: selectedSessionId,
                sessionId: item.sessionId,
                visibleSessionIds: visibleSessionIds
            )
            if !shouldNotify, appActive {
                UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [item.sessionId])
            }
            guard ActionNotificationPolicy.shouldPost(
                alreadyPosted: postedIds.contains(item.sessionId),
                shouldNotify: shouldNotify
            ) else { continue }
            postedIds.insert(item.sessionId)
            post(item)
        }
    }

    private func resync() {
        sync(
            items: lastItems,
            enabled: lastEnabled,
            selectedSessionId: lastSelectedSessionId,
            visibleSessionIds: lastVisibleSessionIds
        )
    }

    private func registerCategories() {
        let allow = UNNotificationAction(
            identifier: ActionNotificationAction.allow,
            title: "Allow",
            options: []
        )
        let deny = UNNotificationAction(
            identifier: ActionNotificationAction.deny,
            title: "Don't Allow",
            options: [.destructive]
        )
        let remember = UNNotificationAction(
            identifier: ActionNotificationAction.remember,
            title: "Remember",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: ActionNotificationAction.permissionCategory,
            actions: [allow, deny, remember],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    private func observeAppActivation() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.resync()
            }
        })
        observers.append(center.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.resync()
            }
        })
    }

    private func post(_ item: ActionNotificationItem) {
        let content = UNMutableNotificationContent()
        content.title = item.title
        content.body = ActionNotificationPolicy.body(reason: item.reason, detail: item.detail)
        content.sound = .default
        if let category = ActionNotificationPolicy.categoryIdentifier(reason: item.reason) {
            content.categoryIdentifier = category
        }
        var userInfo: [String: String] = [
            "sessionId": item.sessionId,
            "reason": item.reason,
        ]
        if let requestId = item.requestId {
            userInfo["requestId"] = requestId
        }
        content.userInfo = userInfo
        let request = UNNotificationRequest(identifier: item.sessionId, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { [logger] error in
            if let error {
                logger.error("Notification could not be posted: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func updateBadge(count: Int) {
        NSApp.dockTile.badgeLabel = count > 0 ? "\(count)" : nil
    }
}
