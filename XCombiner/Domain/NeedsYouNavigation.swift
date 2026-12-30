import Foundation

enum NeedsYouNavigation {
    static func waitingSessions(from sessions: [SessionSummary]) -> [SessionSummary] {
        sessions.filter { $0.status == .waiting }
    }

    static func reason(toolName: String) -> String {
        switch toolName {
        case "AskUserQuestion":
            return "answer"
        case "ExitPlanMode":
            return "plan approval"
        default:
            return "permission"
        }
    }

    static func nextSessionId(after currentId: String?, in sessions: [SessionSummary]) -> String? {
        let waiting = waitingSessions(from: sessions)
        guard !waiting.isEmpty else { return nil }
        guard let currentId, let index = waiting.firstIndex(where: { $0.sessionId == currentId }) else {
            return waiting.first?.sessionId
        }
        return waiting[(index + 1) % waiting.count].sessionId
    }
}
