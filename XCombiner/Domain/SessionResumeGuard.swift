import Foundation

enum SessionResumeGuard {
    static func canResume(sessionId: String, agents: [ExternalAgent]) -> Bool {
        !agents.contains { $0.sessionId == sessionId }
    }
}

struct ExternalAgent: Hashable, Sendable {
    let sessionId: String
    let cwd: String
    let kind: String
    let status: String
    let waitingFor: String?
    let pid: Int?
}
