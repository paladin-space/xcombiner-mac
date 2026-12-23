import Foundation

/// Fallback host that talks to the CLI with `--permission-prompt-tool`.
/// Milestone 2 keeps this type behind `AgentClient` so the SDK helper can be replaced.
final class MCPAgentClient: AgentClient, @unchecked Sendable {
    private let cliPath: String

    init(cliPath: String) {
        self.cliPath = cliPath
    }

    func listSessions(in directory: URL, limit: Int, offset: Int) async throws -> [SessionSummary] {
        throw fallbackError("History needs the Agent SDK helper.")
    }

    func loadMessages(sessionId: String, in directory: URL, limit: Int, offset: Int) async throws -> [ChatMessage] {
        throw fallbackError("History needs the Agent SDK helper.")
    }

    func startSession(_ request: StartSessionRequest) async throws -> AsyncStream<AgentEvent> {
        throw fallbackError("MCP fallback is reserved for a helper failure. Use the SDK helper in this build.")
    }

    func send(sessionKey: String, text: String) async throws {
        throw fallbackError("MCP fallback is not active.")
    }

    func answerPermission(sessionKey: String, requestId: String, decision: PermissionDecision, request: PermissionRequest) async throws {
        throw fallbackError("MCP fallback is not active.")
    }

    func interrupt(sessionKey: String) async throws {
        throw fallbackError("MCP fallback is not active.")
    }

    func close(sessionKey: String) async throws {}

    private func fallbackError(_ message: String) -> NSError {
        NSError(domain: "XCombiner.MCP", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
