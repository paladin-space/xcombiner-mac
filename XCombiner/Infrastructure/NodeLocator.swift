import Foundation

struct NodeLocator: Sendable {
    var fileExists: @Sendable (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    var bundledNodePath: String? = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/node").path

    func locate() -> String? {
        if let bundledNodePath, fileExists(bundledNodePath) {
            return bundledNodePath
        }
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
