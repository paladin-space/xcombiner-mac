import Foundation

struct ChatRuntime: Equatable {
    var sessionKey: String?
    var sessionId: String?
    var cwd: URL
    var status: SessionStatus = .idle
    var lastActivity = Date()
    var liveText = ""
    var pendingStream = ""
    var messages: [ChatMessage] = []
    var historyStartOffset = 0
    var canLoadEarlierHistory = false
    var permissionQueue = PermissionQueue()
    var pendingPermission: PermissionRequest?
    var pendingQuestions: [UserQuestion] = []
    var pendingPlan: PlanApproval?
    var modelName: String
    var effort: String
    var permissionMode: String
    var awaitingContinue = false
    var draft = ""
    var turnStartedAt: Date?
    var expandedGroups: Set<String> = []
    var expandedCalls: Set<String> = []
    var expandedPastes: Set<String> = []
    var pendingResults: [String: ToolResult] = [:]

    var isLive: Bool { sessionKey != nil }

    var isWorking: Bool { status == .working }

    var waitingFor: String? {
        guard status == .waiting, let pendingPermission else { return nil }
        return NeedsYouNavigation.reason(toolName: pendingPermission.toolName)
    }

    mutating func showCurrentPermission() {
        pendingPermission = permissionQueue.current
        if let pendingPermission {
            pendingQuestions = DecisionParser.questions(from: pendingPermission)
            pendingPlan = DecisionParser.plan(from: pendingPermission)
            status = .waiting
        } else {
            pendingQuestions = []
            pendingPlan = nil
        }
    }

    mutating func clearPermissions() {
        permissionQueue.removeAll()
        pendingPermission = nil
        pendingQuestions = []
        pendingPlan = nil
    }
}
