import Foundation

enum ConcurrentSessionQueue {
    static func canStart(workingCount: Int, limit: Int) -> Bool {
        workingCount < max(limit, 1)
    }
}
