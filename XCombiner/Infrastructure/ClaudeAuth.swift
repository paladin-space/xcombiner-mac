import Foundation

struct ClaudeAuth: Sendable {
    let cliPath: String

    func isLoggedIn() throws -> Bool {
        let result = try ProcessRunner.run(executable: cliPath, arguments: ["auth", "status"])
        if result.stdout.lowercased().contains("\"loggedin\":true") || result.stdout.lowercased().contains("\"logged_in\":true") {
            return true
        }
        if result.status == 0 && result.stdout.lowercased().contains("logged in") {
            return true
        }
        return result.status == 0 && !result.stdout.lowercased().contains("not logged")
    }

    func login(console: Bool) throws {
        var arguments = ["auth", "login"]
        if console { arguments.append("--console") }
        _ = try ProcessRunner.run(executable: cliPath, arguments: arguments)
    }

    func version() throws -> String {
        let result = try ProcessRunner.run(executable: cliPath, arguments: ["--version"])
        return result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
