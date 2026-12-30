import Foundation

enum TerminalHandoff {
    static func isSessionId(_ value: String) -> Bool {
        UUID(uuidString: value) != nil
    }

    static func sessionId(chatId: String, sessionId: String?) -> String? {
        if let sessionId, isSessionId(sessionId) { return sessionId }
        if isSessionId(chatId) { return chatId }
        return nil
    }

    static func command(cliPath: String, cwd: String, sessionId: String) -> String? {
        guard isSessionId(sessionId), !cliPath.isEmpty, !cwd.isEmpty else { return nil }
        return "cd \(shellQuote(cwd)) && \(shellQuote(cliPath)) --resume \(shellQuote(sessionId))"
    }

    static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
