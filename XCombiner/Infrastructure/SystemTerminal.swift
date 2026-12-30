import AppKit
import Foundation

enum SystemTerminal {
    static func open(command: String) async throws {
        let scriptURL = try writeCommandFile(command)
        guard let terminalURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            throw handoffError("Terminal could not be opened.")
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        do {
            _ = try await NSWorkspace.shared.open(
                [scriptURL],
                withApplicationAt: terminalURL,
                configuration: configuration
            )
        } catch {
            throw handoffError(error.localizedDescription)
        }
    }

    static func activate() async throws {
        let bundleId = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.googlecode.iterm2") != nil
            ? "com.googlecode.iterm2"
            : "com.apple.Terminal"
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) else {
            throw handoffError("Terminal could not be opened.")
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at: appURL, configuration: configuration)
        } catch {
            throw handoffError(error.localizedDescription)
        }
    }

    private static func writeCommandFile(_ command: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("XCombiner", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("resume-\(UUID().uuidString).command")
        let script = """
        #!/bin/zsh
        \(command)
        """
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    private static func handoffError(_ message: String) -> NSError {
        NSError(domain: "XCombiner", code: 8, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
