import Foundation

enum GroupingMode: String, Codable, CaseIterable, Sendable {
    case project
    case status
    case rules
}

enum RuleField: String, Codable, CaseIterable, Sendable {
    case folder
    case branch
    case title
}

enum RuleOperator: String, Codable, CaseIterable, Sendable {
    case equals
    case startsWith
    case contains
}

enum UnmatchedPlacement: String, Codable, Sendable {
    case project
    case other
}

struct GroupingRule: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var field: RuleField
    var op: RuleOperator
    var value: String
    var group: String

    init(id: UUID = UUID(), field: RuleField = .title, op: RuleOperator = .contains, value: String = "", group: String = "New group") {
        self.id = id
        self.field = field
        self.op = op
        self.value = value
        self.group = group
    }
}

struct ChatGroup: Identifiable, Equatable, Sendable {
    var id: String { name }
    let name: String
    let sessions: [SessionSummary]
}

enum ChatGrouping {
    static func groups(
        sessions: [SessionSummary],
        folders: [URL],
        mode: GroupingMode,
        rules: [GroupingRule],
        unmatched: UnmatchedPlacement
    ) -> [ChatGroup] {
        let visible = sessions.filter { $0.status != .waiting }
        let named = visible.map { session in
            (session, groupName(for: session, folders: folders, mode: mode, rules: rules, unmatched: unmatched))
        }
        let order = groupOrder(mode: mode, rules: rules, folders: folders, names: named.map(\.1))
        return order.compactMap { name in
            let rows = named.filter { $0.1 == name }.map(\.0)
            guard !rows.isEmpty else { return nil }
            return ChatGroup(name: name, sessions: rows)
        }
    }

    static func matches(_ rule: GroupingRule, session: SessionSummary, projectName: String) -> Bool {
        let want = rule.value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !want.isEmpty else { return false }
        let have: String
        switch rule.field {
        case .folder:
            have = projectName.lowercased()
        case .branch:
            have = (session.gitBranch ?? "").lowercased()
        case .title:
            have = session.title.lowercased()
        }
        switch rule.op {
        case .equals:
            return have == want
        case .startsWith:
            return have.hasPrefix(want)
        case .contains:
            return have.contains(want)
        }
    }

    static func matchingRule(for session: SessionSummary, projectName: String, rules: [GroupingRule]) -> GroupingRule? {
        rules.first { matches($0, session: session, projectName: projectName) }
    }

    private static func groupName(
        for session: SessionSummary,
        folders: [URL],
        mode: GroupingMode,
        rules: [GroupingRule],
        unmatched: UnmatchedPlacement
    ) -> String {
        let project = projectName(for: session, folders: folders)
        switch mode {
        case .project:
            return project
        case .status:
            return session.status == .done || session.status == .idle ? "Done" : "Working"
        case .rules:
            if let rule = matchingRule(for: session, projectName: project, rules: rules) {
                let name = rule.group.trimmingCharacters(in: .whitespacesAndNewlines)
                return name.isEmpty ? "No name" : name
            }
            return unmatched == .other ? "Other" : project
        }
    }

    private static func groupOrder(mode: GroupingMode, rules: [GroupingRule], folders: [URL], names: [String]) -> [String] {
        var order: [String] = []
        switch mode {
        case .status:
            order = ["Working", "Done"]
        case .rules:
            order = rules.map {
                let name = $0.group.trimmingCharacters(in: .whitespacesAndNewlines)
                return name.isEmpty ? "No name" : name
            }
        case .project:
            break
        }
        order.append(contentsOf: folders.map(\.lastPathComponent))
        order.append("Other")
        for name in names where !order.contains(name) {
            order.append(name)
        }
        var seen: Set<String> = []
        return order.filter { seen.insert($0).inserted }
    }

    static func projectName(for session: SessionSummary, folders: [URL]) -> String {
        folders.first { $0.path == session.cwd }?.lastPathComponent
            ?? URL(fileURLWithPath: session.cwd).lastPathComponent
    }
}
