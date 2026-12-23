import Foundation

enum IdleTimeoutPolicy {
    static let defaultMinutes = 10

    static func shouldClose(lastActivity: Date, now: Date, timeoutMinutes: Int, status: SessionStatus) -> Bool {
        guard status == .idle || status == .done else { return false }
        return now.timeIntervalSince(lastActivity) >= Double(timeoutMinutes * 60)
    }
}
