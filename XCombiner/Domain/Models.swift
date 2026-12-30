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
    var id: String { toolUseId ?? "\(kind.rawValue)-\(title)-\(detail)" }
    let kind: ChatCardKind
    let title: String
    let detail: String
    var toolUseId: String? = nil
    var input: String = ""
    var output: String = ""
    var isError: Bool = false
    var filePath: String? = nil
    var additions: Int? = nil
    var deletions: Int? = nil
}

enum TranscriptStyle: String, CaseIterable, Sendable {
    case compact
    case detailed
}

struct ChatMessage: Identifiable, Hashable, Sendable {
    let id: String
    let role: String
    var text: String
    var cards: [ChatCard]
    var timestamp: Date? = nil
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

struct CatalogModel: Equatable, Identifiable, Sendable {
    var id: String { value }
    let value: String
    let resolvedModel: String
    let displayName: String
    let description: String
    let overflow: Bool

    func matches(_ modelName: String) -> Bool {
        value == modelName || (!resolvedModel.isEmpty && resolvedModel == modelName)
    }
}

enum ModelCatalog {
    static let fallback: [CatalogModel] = [
        CatalogModel(value: "haiku", resolvedModel: "", displayName: "Haiku", description: "", overflow: false),
        CatalogModel(value: "sonnet", resolvedModel: "", displayName: "Sonnet", description: "", overflow: false),
        CatalogModel(value: "opus", resolvedModel: "", displayName: "Opus", description: "", overflow: false),
    ]

    static func models(from live: [CatalogModel]) -> [CatalogModel] {
        live.isEmpty ? fallback : live
    }

    static func primary(in models: [CatalogModel]) -> [CatalogModel] {
        models.filter { !$0.overflow }
    }

    static func overflow(in models: [CatalogModel]) -> [CatalogModel] {
        models.filter(\.overflow)
    }

    static func displayName(for modelName: String, in models: [CatalogModel]) -> String {
        models.first { $0.matches(modelName) }?.displayName ?? modelName.capitalized
    }
}
