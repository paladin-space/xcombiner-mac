import Foundation

struct NodeLocator: Sendable {
    var fileExists: @Sendable (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }

    func locate() -> String? {
        let candidates = [
            "/opt/homebrew/bin/node",
            "/usr/local/bin/node",
        ]
        if let found = candidates.first(where: fileExists) {
            return found
        }
        return ProcessInfo.processInfo.environment["PATH"]?
            .split(separator: ":")
            .map { "\($0)/node" }
            .first(where: fileExists)
    }
}
