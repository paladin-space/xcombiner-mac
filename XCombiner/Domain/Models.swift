import Foundation

enum SessionStatus: String, Codable, Sendable {
    case idle
    case working
    case waiting
    case done
}

enum ChatCardKind: String, Codable, Sendable {
    case tool
    case edit
    case result
}

struct ChatCard: Identifiable, Hashable, Sendable {
    var id: String { "\(kind.rawValue)-\(title)-\(detail)" }
    let kind: ChatCardKind
    let title: String
    let detail: String
}

struct ChatMessage: Identifiable, Hashable, Sendable {
    let id: String
    let role: String
    var text: String
    var cards: [ChatCard]
}

struct SessionSummary: Identifiable, Hashable, Sendable {
    var id: String { sessionId }
    let sessionId: String
    let title: String
    let cwd: String
    let gitBranch: String?
    let lastModified: Date
    var status: SessionStatus
    var isExternal: Bool
    var waitingFor: String?
}

struct PermissionSuggestion: Hashable, Sendable {
    let ruleText: String
    let destination: String
}

struct PermissionRequest: Identifiable, Hashable, Sendable {
    let id: String
    let sessionKey: String
    let toolName: String
    let detail: String
    let inputJSON: String
    let suggestions: [PermissionSuggestion]
}

struct UserQuestionOption: Hashable, Sendable {
    let label: String
    let description: String
}

struct UserQuestion: Identifiable, Hashable, Sendable {
    var id: String { question }
    let question: String
    let header: String
    let options: [UserQuestionOption]
    let multiSelect: Bool
}

struct PlanApproval: Hashable, Sendable {
    let plan: String
}

enum PermissionDecision: Sendable {
    case allowOnce
    case alwaysAllow
    case deny
    case answerQuestions([String: String])
    case approvePlan
    case keepPlanning(String)
}

struct CLIInstall: Sendable {
    let path: String
    let version: String
}

enum CLISupport: Equatable, Sendable {
    case supported
    case warnNewerPatch(String)
    case unsupported(String)
}
