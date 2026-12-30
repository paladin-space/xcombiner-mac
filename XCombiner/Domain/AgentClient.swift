import Foundation

protocol AgentClient: Sendable {
    func listSessions(in directory: URL, limit: Int, offset: Int) async throws -> [SessionSummary]
    func loadMessages(sessionId: String, in directory: URL, limit: Int, offset: Int) async throws -> [ChatMessage]
    func loadLatestMessages(sessionId: String, in directory: URL, limit: Int) async throws -> HistoryTail
    func startSession(_ request: StartSessionRequest) async throws -> AsyncStream<AgentEvent>
    func send(sessionKey: String, text: String) async throws
    func answerPermission(sessionKey: String, requestId: String, decision: PermissionDecision, request: PermissionRequest) async throws
    func interrupt(sessionKey: String) async throws
    func close(sessionKey: String) async throws
    func capabilities(sessionKey: String) async throws -> SessionCatalog
    func listModels(in directory: URL) async throws -> [CatalogModel]
    func summarize(prompt: String, systemPrompt: String, cwd: URL, model: String, effort: String) async throws -> String
    func loadUsage() async throws -> UsageSnapshot
}

struct HistoryTail: Sendable {
    let messages: [ChatMessage]
    let offset: Int
    let total: Int
}

struct StartSessionRequest: Sendable {
    let sessionKey: String
    let cwd: URL
    let prompt: String
    let model: String
    let effort: String
    let resumeSessionId: String?
    let fork: Bool
    let permissionMode: String
}

enum AgentEvent: Sendable {
    case started(sessionKey: String)
    case stream(sessionKey: String, sessionId: String?, text: String)
    case assistant(sessionKey: String, sessionId: String?, text: String, cards: [ChatCard])
    case toolResults(sessionKey: String, results: [ToolResult])
    case permission(PermissionRequest)
    case result(sessionKey: String, sessionId: String?, text: String)
    case closed(sessionKey: String, sessionId: String?)
    case failed(sessionKey: String?, message: String)
}
