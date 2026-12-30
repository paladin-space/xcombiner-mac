import Foundation

enum BangCommand {
    static func command(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("!") else { return nil }
        let command = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        return command.isEmpty ? nil : command
    }

    static func needsTerminal(_ command: String) -> Bool {
        let tokens = command.split(whereSeparator: \.isWhitespace).map { $0.lowercased() }
        guard let first = tokens.first else { return false }
        let binary = URL(fileURLWithPath: first).lastPathComponent
        if interactiveBinaries.contains(binary) { return true }
        if tokens.dropFirst().contains("login") || tokens.dropFirst().contains("auth") { return true }
        if binary == "python" || binary == "python3" || binary == "node" || binary == "irb" {
            return tokens.count == 1
        }
        return false
    }

    static func suggestedCommands(in text: String) -> [String] {
        guard asksToRunInShell(text) else { return [] }
        var found: [String] = []
        if let named = namedCommand(in: text) {
            found.append(named)
        }
        found.append(contentsOf: backtickCommands(in: text))
        found.append(contentsOf: fencedCommands(in: text))
        var unique: [String] = []
        for command in found {
            let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isRunnableInvocation(trimmed), !unique.contains(trimmed) else { continue }
            unique.append(trimmed)
            if unique.count == 3 { break }
        }
        return unique
    }

    static func transcript(command: String, output: String, exitCode: Int32?) -> String {
        var lines = ["! \(command)"]
        let body = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if !body.isEmpty {
            lines.append(String(body.prefix(20_000)))
        }
        if let exitCode, exitCode != 0 {
            lines.append("Exit code: \(exitCode)")
        }
        return lines.joined(separator: "\n\n")
    }

    static func followUpPrompt(command: String, output: String, exitCode: Int32) -> String {
        let body = output.trimmingCharacters(in: .whitespacesAndNewlines)
        let clipped = body.isEmpty ? "(no output)" : String(body.prefix(20_000))
        return """
        I ran this shell command:
        `\(command)`

        Exit code: \(exitCode)
        Output:
        \(clipped)
        """
    }

    private static let interactiveBinaries: Set<String> = [
        "vim", "nvim", "nano", "emacs", "less", "more", "top", "htop",
        "ssh", "sftp", "ftp", "mysql", "psql", "sqlite3", "redis-cli",
    ]

    private static let runnableBinaries: Set<String> = [
        "gcloud", "kubectl", "helm", "gh", "aws", "az", "terraform",
        "npm", "npx", "yarn", "pnpm", "brew", "git", "docker", "podman",
        "claude", "ssh", "curl", "wget", "python", "python3", "node", "go",
        "cargo", "make", "bun", "deno", "psql", "mysql", "redis-cli", "sqlite3",
        "bash", "zsh", "sh",
    ]

    private static func asksToRunInShell(_ text: String) -> Bool {
        let lowered = text.lowercased()
        let markers = [
            "your shell", "in the shell", "in a terminal", "open a terminal",
            "run this command", "run the command", "run the following",
            "у вашій оболонці", "у твоєму терміналі", "виконати у",
            "не можу пройти", "cannot complete", "can't complete", "cannot finish",
        ]
        return markers.contains { lowered.contains($0) }
    }

    private static func backtickCommands(in text: String) -> [String] {
        matches(in: text, pattern: #"`([^`\n]{2,120})`"#)
    }

    private static func fencedCommands(in text: String) -> [String] {
        matches(in: text, pattern: #"```(?:bash|sh|zsh|shell)\n([\s\S]*?)```"#)
            .flatMap { block in
                block.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("#") }
            }
    }

    private static func namedCommand(in text: String) -> String? {
        let patterns = [
            #"(?i)команд[ауе]\s+([A-Za-z0-9._+-]+(?:\s+[A-Za-z0-9._+-]+){0,6})"#,
            #"(?i)command\s+`?([A-Za-z0-9._+-]+(?:\s+[A-Za-z0-9._+/-]+){0,6})`?"#,
        ]
        for pattern in patterns {
            if let match = matches(in: text, pattern: pattern).first {
                return match
            }
        }
        return nil
    }

    private static func isRunnableInvocation(_ text: String) -> Bool {
        guard text.count >= 2, text.count <= 120, !text.contains("\n"), !text.contains("...") else { return false }
        let tokens = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = tokens.first else { return false }
        let binary = URL(fileURLWithPath: first).lastPathComponent.lowercased()
        let known = runnableBinaries.contains(binary) || interactiveBinaries.contains(binary) || first.hasPrefix("./") || first.hasPrefix("/")
        guard known, tokens.count >= 2 || interactiveBinaries.contains(binary) else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._+-/=:@"))
        return text.unicodeScalars.allSatisfy { allowed.contains($0) || $0 == " " }
    }

    private static func matches(in text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard match.numberOfRanges > 1, let captured = Range(match.range(at: 1), in: text) else { return nil }
            return String(text[captured])
        }
    }
}
