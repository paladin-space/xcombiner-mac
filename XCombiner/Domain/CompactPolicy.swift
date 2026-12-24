import Foundation

enum CompactPolicy {
    static let command = "/compact"
    static let warning = "Compact uses your Claude plan limits. XCombiner never runs it automatically."

    static func isAutomatic() -> Bool {
        false
    }
}
