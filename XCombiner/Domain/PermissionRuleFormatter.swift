import Foundation

enum PermissionRuleFormatter {
    static func describe(toolName: String, input: [String: Any], suggestions: [[String: Any]]) -> [PermissionSuggestion] {
        let fromSDK = suggestions.compactMap(describeSuggestion)
        if !fromSDK.isEmpty { return fromSDK }
        return [PermissionSuggestion(ruleText: fallbackRule(toolName: toolName, input: input), destination: "session")]
    }

    static func fallbackRule(toolName: String, input: [String: Any]) -> String {
        if toolName == "Bash", let command = input["command"] as? String {
            let first = command.split(separator: " ").first.map(String.init) ?? command
            return "Bash(\(first):*)"
        }
        return toolName
    }

    static func ruleValue(from suggestion: PermissionSuggestion, fallbackTool: String) -> (toolName: String, ruleContent: String?) {
        let text = suggestion.ruleText
        guard let open = text.firstIndex(of: "("), text.hasSuffix(")") else {
            return (text.isEmpty ? fallbackTool : text, nil)
        }
        let tool = String(text[..<open])
        let content = String(text[text.index(after: open)..<text.index(before: text.endIndex)])
        return (tool.isEmpty ? fallbackTool : tool, content.isEmpty ? nil : content)
    }

    private static func describeSuggestion(_ suggestion: [String: Any]) -> PermissionSuggestion? {
        let destination = suggestion["destination"] as? String ?? "session"
        guard let rules = suggestion["rules"] as? [[String: Any]], let first = rules.first else {
            if let mode = suggestion["mode"] as? String {
                return PermissionSuggestion(ruleText: "mode \(mode)", destination: destination)
            }
            return nil
        }
        let tool = first["toolName"] as? String ?? "tool"
        if let content = first["ruleContent"] as? String, !content.isEmpty {
            return PermissionSuggestion(ruleText: "\(tool)(\(content))", destination: destination)
        }
        return PermissionSuggestion(ruleText: tool, destination: destination)
    }
}
