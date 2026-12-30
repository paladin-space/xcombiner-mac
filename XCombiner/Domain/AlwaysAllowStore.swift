import Foundation

struct AlwaysAllowRule: Equatable, Codable, Identifiable, Sendable {
    var toolName: String
    var ruleContent: String?

    var id: String { displayText }

    var displayText: String {
        guard let ruleContent, !ruleContent.isEmpty else { return toolName }
        return "\(toolName)(\(ruleContent))"
    }
}

enum AlwaysAllowPolicy {
    static func rules(from request: PermissionRequest) -> [AlwaysAllowRule] {
        request.suggestions.compactMap(rule(from:))
    }

    static func allows(_ request: PermissionRequest, rules: [AlwaysAllowRule]) -> Bool {
        guard request.toolName != "AskUserQuestion", request.toolName != "ExitPlanMode" else { return false }
        let input = (try? JSONSerialization.jsonObject(with: Data(request.inputJSON.utf8))) as? [String: Any] ?? [:]
        if request.toolName == "Bash", let command = input["command"] as? String {
            return bashAllowed(command, rules: rules)
        }
        return rules.contains { matches($0, toolName: request.toolName, input: input) }
    }

    static func matches(_ rule: AlwaysAllowRule, toolName: String, input: [String: Any]) -> Bool {
        guard rule.toolName == toolName else { return false }
        guard let content = rule.ruleContent, !content.isEmpty else { return true }
        if toolName == "Bash", let command = input["command"] as? String {
            return bashAllowed(command, rules: [rule])
        }
        if let path = input["file_path"] as? String ?? input["path"] as? String {
            return pathMatches(path, rule: content)
        }
        return false
    }

    private static func rule(from suggestion: PermissionSuggestion) -> AlwaysAllowRule? {
        let parsed = PermissionRuleFormatter.ruleValue(from: suggestion, fallbackTool: suggestion.ruleText)
        guard !parsed.toolName.isEmpty, !parsed.toolName.hasPrefix("mode ") else { return nil }
        return AlwaysAllowRule(toolName: parsed.toolName, ruleContent: parsed.ruleContent)
    }

    private static func bashAllowed(_ command: String, rules: [AlwaysAllowRule]) -> Bool {
        let bashRules = rules.filter { $0.toolName == "Bash" }
        guard !bashRules.isEmpty else { return false }
        if bashRules.contains(where: { ($0.ruleContent ?? "").isEmpty }) { return true }
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        if bashRules.contains(where: { $0.ruleContent == trimmed }) { return true }
        guard let segments = AllowedCommand.segments(in: trimmed) else { return false }
        return segments.allSatisfy { segment in
            bashRules.contains { rule in
                guard let content = rule.ruleContent, !content.isEmpty else { return true }
                return bashMatches(segment, rule: content)
            }
        }
    }

    private static func bashMatches(_ command: String, rule: String) -> Bool {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        if rule.hasSuffix(":*") {
            return prefixMatches(trimmed, prefix: String(rule.dropLast(2)))
        }
        if rule.hasSuffix(" *") {
            return prefixMatches(trimmed, prefix: String(rule.dropLast(2)))
        }
        return trimmed == rule
    }

    private static func prefixMatches(_ command: String, prefix: String) -> Bool {
        command == prefix || command.hasPrefix(prefix + " ") || command.hasPrefix(prefix + "\t")
    }

    private static func pathMatches(_ path: String, rule: String) -> Bool {
        if rule.hasSuffix(":*") || rule.hasSuffix("/**") {
            let prefix = rule.hasSuffix("/**") ? String(rule.dropLast(3)) : String(rule.dropLast(2))
            return path == prefix || path.hasPrefix(prefix.hasSuffix("/") ? prefix : prefix + "/")
        }
        return path == rule
    }
}

final class AlwaysAllowStore {
    private let url: URL

    init(url: URL = AppSupportPaths.root().appendingPathComponent("always-allow.json")) {
        self.url = url
    }

    func rules() -> [AlwaysAllowRule] {
        guard let data = try? Data(contentsOf: url),
              let rules = try? JSONDecoder().decode([AlwaysAllowRule].self, from: data) else {
            return []
        }
        return rules
    }

    func add(_ incoming: [AlwaysAllowRule]) {
        var stored = rules()
        for rule in incoming where !stored.contains(rule) {
            stored.append(rule)
        }
        save(stored)
    }

    func remove(_ rule: AlwaysAllowRule) {
        save(rules().filter { $0 != rule })
    }

    private func save(_ rules: [AlwaysAllowRule]) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(rules) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
