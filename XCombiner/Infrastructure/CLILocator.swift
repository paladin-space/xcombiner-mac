import Foundation

struct CLILocator: Sendable {
    var overridePath: String?
    var fileExists: @Sendable (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    var homeDirectory: String = NSHomeDirectory()

    func locate() -> String? {
        if let overridePath, fileExists(overridePath) {
            return overridePath
        }
        let candidates = [
            "\(homeDirectory)/.local/bin/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
        ]
        return candidates.first(where: fileExists)
    }
}
