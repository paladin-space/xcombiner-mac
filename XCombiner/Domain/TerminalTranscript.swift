import Foundation

enum TerminalTranscript {
    static let outputLimit = 20_000

    static func injectableCommand(_ command: String) -> String? {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 2_000 else { return nil }
        guard !trimmed.contains(where: { $0 == "\n" || $0 == "\r" || $0 == "\0" }) else { return nil }
        return trimmed
    }

    static func clipped(_ output: String) -> String {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > outputLimit else { return trimmed }
        return String(trimmed.suffix(outputLimit))
    }

    static func followUp(command: String?, output: String) -> String {
        let body = clipped(output)
        let clippedBody = body.isEmpty ? "(no output)" : body
        if let command, !command.isEmpty {
            return """
            I ran this in the terminal:
            `\(command)`

            Output:
            \(clippedBody)
            """
        }
        return """
        Terminal output:
        \(clippedBody)
        """
    }

    static func chatLine(command: String?, output: String) -> String {
        let body = clipped(output)
        if let command, !command.isEmpty {
            return body.isEmpty ? "! \(command)" : "! \(command)\n\n\(body)"
        }
        return body.isEmpty ? "Terminal output" : body
    }
}
