import Foundation

enum CLIVersionPolicy {
    static let supportedCLI = "2.1.357"
    static let pinnedSDK = "0.3.357"

    static func evaluate(_ version: String) -> CLISupport {
        let parsed = parse(version)
        guard let parsed else {
            return .unsupported("Claude Code version could not be read.")
        }
        if parsed.major != 2 || parsed.minor != 1 {
            return .unsupported("This XCombiner build supports Claude Code 2.1.x. Found \(version).")
        }
        if parsed.patch < 357 {
            return .unsupported("Update Claude Code to 2.1.357 or later. Found \(version).")
        }
        if parsed.patch > 357 {
            return .warnNewerPatch("Claude Code \(version) is newer than the tested 2.1.357. Sessions still start.")
        }
        return .supported
    }

    static func parse(_ raw: String) -> (major: Int, minor: Int, patch: Int)? {
        let token = raw.split(separator: " ").first.map(String.init) ?? raw
        let parts = token.split(separator: ".").compactMap { Int($0) }
        guard parts.count >= 3 else { return nil }
        return (parts[0], parts[1], parts[2])
    }
}
