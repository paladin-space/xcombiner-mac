import Foundation

enum AllowedCommand {
    static let suggestions = ["cd", "ls", "pwd", "grep", "rg", "cat", "head", "tail", "wc", "find", "git"]

    static func rule(from raw: String) -> AlwaysAllowRule? {
        guard let command = normalized(raw) else { return nil }
        return AlwaysAllowRule(toolName: "Bash", ruleContent: "\(command):*")
    }

    static func normalized(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("Bash("), text.hasSuffix(")") {
            text = String(text.dropFirst(5).dropLast())
        }
        if text.hasSuffix(":*") {
            text = String(text.dropLast(2))
        } else if text.hasSuffix(" *") {
            text = String(text.dropLast(2))
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValid(text) else { return nil }
        return text
    }

    static func isCommandRule(_ rule: AlwaysAllowRule) -> Bool {
        guard rule.toolName == "Bash", let content = rule.ruleContent else { return false }
        return normalized(content) != nil && (content.hasSuffix(":*") || content.hasSuffix(" *"))
    }

    static func displayName(for rule: AlwaysAllowRule) -> String {
        normalized(rule.ruleContent ?? "") ?? rule.displayText
    }

    static func segments(in command: String) -> [String]? {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var parts: [String] = []
        var current = ""
        var index = trimmed.startIndex
        var quote: Character?
        var escaped = false

        while index < trimmed.endIndex {
            let character = trimmed[index]
            if escaped {
                current.append(character)
                escaped = false
                index = trimmed.index(after: index)
                continue
            }
            if character == "\\" && quote != "'" {
                current.append(character)
                escaped = true
                index = trimmed.index(after: index)
                continue
            }
            if let active = quote {
                current.append(character)
                if character == active { quote = nil }
                index = trimmed.index(after: index)
                continue
            }
            if character == "'" || character == "\"" {
                quote = character
                current.append(character)
                index = trimmed.index(after: index)
                continue
            }
            if character == "`" || startsSubstitution(trimmed, at: index) {
                return nil
            }
            if let operatorLength = operatorLength(in: trimmed, at: index) {
                let segment = current.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !segment.isEmpty else { return nil }
                parts.append(segment)
                current = ""
                index = trimmed.index(index, offsetBy: operatorLength)
                continue
            }
            current.append(character)
            index = trimmed.index(after: index)
        }

        guard quote == nil, !escaped else { return nil }
        let segment = current.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !segment.isEmpty else { return nil }
        parts.append(segment)
        return parts
    }

    private static func isValid(_ command: String) -> Bool {
        guard !command.isEmpty, command.count <= 80 else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._+- /"))
        return command.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private static func startsSubstitution(_ command: String, at index: String.Index) -> Bool {
        command[index] == "$" && command.index(after: index) < command.endIndex && command[command.index(after: index)] == "("
    }

    private static func operatorLength(in command: String, at index: String.Index) -> Int? {
        let rest = command[index...]
        if rest.hasPrefix("&&") || rest.hasPrefix("||") || rest.hasPrefix("|&") { return 2 }
        if rest.hasPrefix("|") || rest.hasPrefix(";") || rest.hasPrefix("&") || rest.hasPrefix("\n") { return 1 }
        return nil
    }
}
