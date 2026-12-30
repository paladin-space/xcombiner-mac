import Foundation

enum ActionNotificationAction {
    static let allow = "allow"
    static let deny = "deny"
    static let remember = "remember"
    static let permissionCategory = "permission"
}

struct ActionNotificationItem: Equatable, Sendable {
    var sessionId: String
    var title: String
    var reason: String
    var requestId: String? = nil
    var detail: String? = nil
    var toolName: String? = nil
}

enum ActionNotificationPolicy {
    static func items(
        sessions: [SessionSummary],
        awaitingContinueIds: Set<String>,
        liveWaiting: [ActionNotificationItem] = []
    ) -> [ActionNotificationItem] {
        var items = sessions.compactMap { session -> ActionNotificationItem? in
            guard session.status == .waiting else { return nil }
            return ActionNotificationItem(
                sessionId: session.sessionId,
                title: session.title,
                reason: session.waitingFor ?? "permission"
            )
        }
        for session in sessions where awaitingContinueIds.contains(session.sessionId) {
            if items.contains(where: { $0.sessionId == session.sessionId }) { continue }
            items.append(ActionNotificationItem(
                sessionId: session.sessionId,
                title: session.title,
                reason: "continue"
            ))
        }
        for live in liveWaiting {
            if let index = items.firstIndex(where: { $0.sessionId == live.sessionId }) {
                items[index] = live
            } else {
                items.append(live)
            }
        }
        return items
    }

    static func shouldNotify(
        enabled: Bool,
        appActive: Bool,
        selectedSessionId: String?,
        sessionId: String,
        visibleSessionIds: Set<String> = []
    ) -> Bool {
        let visible = visibleSessionIds.isEmpty ? Set(selectedSessionId.map { [$0] } ?? []) : visibleSessionIds
        return enabled && !(appActive && visible.contains(sessionId))
    }

    static func shouldPost(alreadyPosted: Bool, shouldNotify: Bool) -> Bool {
        shouldNotify && !alreadyPosted
    }

    static func body(reason: String, detail: String? = nil) -> String {
        if let detail {
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        switch reason {
        case "answer":
            return "This chat needs your answer."
        case "plan approval":
            return "This chat needs plan approval."
        case "continue":
            return "This chat is ready to continue."
        default:
            return "This chat needs permission to continue."
        }
    }

    static func categoryIdentifier(reason: String) -> String? {
        reason == "permission" ? ActionNotificationAction.permissionCategory : nil
    }

    static func decision(for action: String) -> PermissionDecision? {
        switch action {
        case ActionNotificationAction.allow:
            return .allowOnce
        case ActionNotificationAction.deny:
            return .deny
        case ActionNotificationAction.remember:
            return .alwaysAllow
        default:
            return nil
        }
    }
}
