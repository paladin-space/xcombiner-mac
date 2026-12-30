import Foundation

enum ToolPresentation {
    static let internalTools: Set<String> = ["ToolSearch"]
    static let alwaysVisibleTools: Set<String> = ["AskUserQuestion", "ExitPlanMode", "EnterPlanMode"]

    static func isInternal(_ name: String) -> Bool {
        internalTools.contains(name)
    }

    static func staysVisible(_ card: ChatCard) -> Bool {
        card.isError || card.kind == .edit || alwaysVisibleTools.contains(card.title)
    }

    static func label(for card: ChatCard, projectPath: String) -> String {
        if card.kind == .edit {
            return relativePath(card.filePath ?? card.detail, projectPath: projectPath)
        }
        if card.title == "Bash" {
            return shortened(relativize(jsonString(card.input, key: "command") ?? card.detail, projectPath: projectPath))
        }
        if let mcp = mcpLabel(card.title) { return mcp }
        let path = card.filePath ?? jsonString(card.input, key: "file_path") ?? jsonString(card.input, key: "path")
        if let path, !path.isEmpty {
            return "\(friendlyToolName(card.title)) \(relativePath(path, projectPath: projectPath))"
        }
        if !card.detail.isEmpty { return "\(friendlyToolName(card.title)) \(shortened(relativize(card.detail, projectPath: projectPath)))" }
        return friendlyToolName(card.title)
    }

    static func summary(for cards: [ChatCard]) -> String {
        let visible = cards.filter { !isInternal($0.title) && !$0.isError && $0.kind != .edit }
        let commands = visible.filter { $0.title == "Bash" }.count
        let tools = visible.count - commands
        var parts: [String] = []
        if commands > 0 {
            parts.append(commands == 1 ? "Ran 1 command" : "Ran \(commands) commands")
        }
        if tools > 0 {
            parts.append(tools == 1 ? "used 1 tool" : "used \(tools) tools")
        }
        if parts.isEmpty { return "Tool activity" }
        if parts.count == 1 { return parts[0].prefix(1).uppercased() + parts[0].dropFirst() }
        return parts[0] + ", " + parts[1]
    }

    static func mcpLabel(_ name: String) -> String? {
        guard name.hasPrefix("mcp__") else { return nil }
        let parts = name.split(separator: "__").map(String.init)
        guard parts.count >= 3 else { return name }
        let server = humanizeServer(parts[1])
        var tool = parts.dropFirst(2).joined(separator: "_")
        let prefix = server.lowercased() + "_"
        if tool.lowercased().hasPrefix(prefix) {
            tool = String(tool.dropFirst(prefix.count))
        }
        return "\(server): \(tool.replacingOccurrences(of: "_", with: " "))"
    }

    static func relativePath(_ path: String, projectPath: String) -> String {
        let trimmedProject = trimmed(projectPath)
        guard !trimmedProject.isEmpty, path.hasPrefix(trimmedProject + "/") else { return path }
        return String(path.dropFirst(trimmedProject.count + 1))
    }

    static func relativize(_ text: String, projectPath: String) -> String {
        let trimmedProject = trimmed(projectPath)
        guard !trimmedProject.isEmpty else { return text }
        return text.replacingOccurrences(of: trimmedProject + "/", with: "")
    }

    private static func trimmed(_ projectPath: String) -> String {
        projectPath.hasSuffix("/") ? String(projectPath.dropLast()) : projectPath
    }

    static func shortened(_ text: String, limit: Int = 72) -> String {
        let line = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? text
        guard line.count > limit else { return line }
        return String(line.prefix(limit - 1)) + "…"
    }

    static func editCounts(_ card: ChatCard) -> String {
        let plus = card.additions ?? 0
        let minus = card.deletions ?? 0
        return "+\(plus) −\(minus)"
    }

    private static func friendlyToolName(_ name: String) -> String {
        name
    }

    private static func humanizeServer(_ raw: String) -> String {
        let stripped = raw.hasPrefix("claude_ai_") ? String(raw.dropFirst("claude_ai_".count)) : raw
        return stripped.replacingOccurrences(of: "_", with: " ")
    }

    private static func jsonString(_ json: String, key: String) -> String? {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let value = object[key] as? String else { return nil }
        return value
    }
}

enum ToolResultBinder {
    static func bind(_ messages: [ChatMessage]) -> [ChatMessage] {
        var outputs: [String: (String, Bool)] = [:]
        for card in messages.flatMap(\.cards) where card.kind == .result {
            guard let id = card.toolUseId, !id.isEmpty else { continue }
            outputs[id] = (card.output, card.isError)
        }
        return messages.compactMap { message in
            var copy = message
            copy.cards = message.cards.compactMap { card in
                guard card.kind != .result else { return nil }
                guard let id = card.toolUseId, let result = outputs[id] else { return card }
                var updated = card
                updated.output = result.0
                updated.isError = result.1
                return updated
            }
            if copy.role == "user", copy.text.isEmpty, copy.cards.isEmpty { return nil }
            if copy.role != "user", copy.text.isEmpty, copy.cards.isEmpty { return nil }
            return copy
        }
    }

    static func apply(_ results: [ToolResult], to messages: [ChatMessage]) -> [ChatMessage] {
        let mapped = Dictionary(uniqueKeysWithValues: results.map { ($0.toolUseId, $0) })
        return messages.map { message in
            var copy = message
            copy.cards = message.cards.map { card in
                guard let id = card.toolUseId, let result = mapped[id] else { return card }
                var updated = card
                updated.output = result.output
                updated.isError = result.isError
                return updated
            }
            return copy
        }
    }
}

struct ToolResult: Hashable, Sendable {
    let toolUseId: String
    let output: String
    let isError: Bool
}
