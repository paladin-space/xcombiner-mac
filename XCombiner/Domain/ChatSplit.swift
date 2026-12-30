import Foundation

enum ChatSplit {
    static let maxPaneCount = 2
    static let minPaneWidth: CGFloat = 280
    static let dividerWidth: CGFloat = 8
    static let defaultRatio: CGFloat = 0.5

    static func newChatId() -> String {
        "new-\(UUID().uuidString)"
    }

    static func isPlaceholder(_ chatId: String) -> Bool {
        chatId.hasPrefix("new-")
    }

    static func clampedRatio(_ ratio: CGFloat) -> CGFloat {
        min(0.75, max(0.25, ratio))
    }
}

struct ChatPane: Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    var chatId: String
}

enum ChatSplitLayout {
    static func canSplit(_ panes: [ChatPane]) -> Bool {
        panes.count < ChatSplit.maxPaneCount
    }

    static func pane(containing chatId: String, in panes: [ChatPane]) -> ChatPane? {
        panes.first { $0.chatId == chatId }
    }

    static func visibleSessionIds(in panes: [ChatPane]) -> Set<String> {
        Set(panes.map(\.chatId).filter { !ChatSplit.isPlaceholder($0) })
    }

    static func opening(
        chatId: String,
        panes: [ChatPane],
        focusedPaneId: UUID
    ) -> ChatSplitOpen {
        if let existing = pane(containing: chatId, in: panes) {
            return .focus(existing.id)
        }
        return .replace(paneId: focusedPaneId, chatId: chatId)
    }

    static func closing(
        paneId: UUID,
        panes: [ChatPane],
        focusedPaneId: UUID
    ) -> (panes: [ChatPane], focusedPaneId: UUID)? {
        guard panes.count > 1, panes.contains(where: { $0.id == paneId }) else { return nil }
        let remaining = panes.filter { $0.id != paneId }
        guard let fallback = remaining.first else { return nil }
        let nextFocus = remaining.contains(where: { $0.id == focusedPaneId }) ? focusedPaneId : fallback.id
        return (remaining, nextFocus)
    }
}

enum ChatSplitOpen: Equatable, Sendable {
    case focus(UUID)
    case replace(paneId: UUID, chatId: String)
}

struct ChatPaneViewState: Equatable {
    var paneId: UUID
    var chatId: String
    var session: SessionSummary?
    var messages: [ChatMessage]
    var liveText: String
    var visibleLiveText: String
    var draft: String
    var pendingPermission: PermissionRequest?
    var pendingQuestions: [UserQuestion]
    var pendingPlan: PlanApproval?
    var canLoadEarlierHistory: Bool
    var isWorking: Bool
    var awaitingContinue: Bool
    var isExternal: Bool
    var canSend: Bool
    var canOpenInTerminal: Bool
    var isNewChatCanvas: Bool
    var turnStartedAt: Date?
    var expandedGroups: Set<String>
    var expandedCalls: Set<String>
    var expandedPastes: Set<String>
    var transcriptProjectPath: String
    var modelName: String
    var permissionMode: String
    var pendingShellCommands: [String]
    var isShellDraft: Bool
    var queuedCount: Int
}
