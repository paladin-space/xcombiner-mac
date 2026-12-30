import Foundation

struct DiffDisplayLine: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case add
        case remove
        case context
        case meta
    }

    var kind: Kind
    var oldNumber: Int?
    var newNumber: Int?
    var prefix: String
    var code: String

    var usesOldSource: Bool { kind == .remove || kind == .context }
    var usesNewSource: Bool { kind == .add || kind == .context }
}

enum FileDiff {
    static let visibleLineLimit = 80

    static func unified(for card: ChatCard) -> String? {
        guard let input = jsonObject(card.input) else { return nil }
        if let edits = input["edits"] as? [[String: Any]] {
            let hunks = edits.compactMap { hunk(old: string($0["old_string"]), new: string($0["new_string"])) }
            return joined(hunks)
        }
        if card.title == "Write" || (input["content"] != nil && input["old_string"] == nil) {
            return hunk(old: "", new: string(input["content"]))
        }
        return hunk(old: string(input["old_string"]), new: string(input["new_string"]))
    }

    static func language(for card: ChatCard) -> String? {
        CodeLanguage.highlightName(forPath: card.filePath ?? card.detail)
    }

    static func hunk(old: String?, new: String?) -> String? {
        let oldLines = lines(old)
        let newLines = lines(new)
        if oldLines.isEmpty, newLines.isEmpty { return nil }
        let prefix = commonPrefix(oldLines, newLines)
        let suffix = commonSuffix(oldLines, newLines, prefix: prefix)
        var rendered: [String] = []
        rendered.append(contentsOf: oldLines.prefix(prefix).map { " " + $0 })
        rendered.append(contentsOf: oldLines.dropFirst(prefix).dropLast(suffix).map { "-" + $0 })
        rendered.append(contentsOf: newLines.dropFirst(prefix).dropLast(suffix).map { "+" + $0 })
        rendered.append(contentsOf: oldLines.suffix(suffix).map { " " + $0 })
        return rendered.joined(separator: "\n")
    }

    static func clipped(_ text: String) -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.count > visibleLineLimit else { return text }
        let hidden = lines.count - visibleLineLimit
        return lines.prefix(visibleLineLimit).joined(separator: "\n") + "\n… \(hidden) more lines"
    }

    static func displayLines(for card: ChatCard) -> [DiffDisplayLine] {
        guard let diff = unified(for: card) else { return [] }
        return displayLines(in: diff)
    }

    static func displayLines(in diff: String) -> [DiffDisplayLine] {
        var oldNumber = 1
        var newNumber = 1
        return diff.split(separator: "\n", omittingEmptySubsequences: false).map { raw in
            let line = String(raw)
            if line.hasPrefix("+++") || line.hasPrefix("---") || line.hasPrefix("@@") || line.hasPrefix("diff ") || line.hasPrefix("index ") || line.hasPrefix("…") {
                return DiffDisplayLine(kind: .meta, oldNumber: nil, newNumber: nil, prefix: "", code: line)
            }
            if line.hasPrefix("+") {
                let item = DiffDisplayLine(kind: .add, oldNumber: nil, newNumber: newNumber, prefix: "+", code: String(line.dropFirst()))
                newNumber += 1
                return item
            }
            if line.hasPrefix("-") {
                let item = DiffDisplayLine(kind: .remove, oldNumber: oldNumber, newNumber: nil, prefix: "-", code: String(line.dropFirst()))
                oldNumber += 1
                return item
            }
            let code = line.hasPrefix(" ") ? String(line.dropFirst()) : line
            let item = DiffDisplayLine(kind: .context, oldNumber: oldNumber, newNumber: newNumber, prefix: " ", code: code)
            oldNumber += 1
            newNumber += 1
            return item
        }
    }

    static func counts(for card: ChatCard) -> (additions: Int, deletions: Int) {
        if let diff = unified(for: card) {
            return counts(in: diff)
        }
        return (card.additions ?? 0, card.deletions ?? 0)
    }

    static func counts(in diff: String) -> (additions: Int, deletions: Int) {
        var additions = 0
        var deletions = 0
        for line in diff.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("+") && !line.hasPrefix("+++") { additions += 1 }
            if line.hasPrefix("-") && !line.hasPrefix("---") { deletions += 1 }
        }
        return (additions, deletions)
    }

    static func visibleLines(_ lines: [DiffDisplayLine], expanded: Bool) -> [DiffDisplayLine] {
        guard !expanded, lines.count > visibleLineLimit else { return lines }
        return Array(lines.prefix(visibleLineLimit))
    }

    static func hiddenChangeCount(_ lines: [DiffDisplayLine], expanded: Bool) -> Int {
        guard !expanded, lines.count > visibleLineLimit else { return 0 }
        let hidden = lines.dropFirst(visibleLineLimit)
        let changes = hidden.filter { $0.kind == .add || $0.kind == .remove }.count
        return changes > 0 ? changes : hidden.count
    }

    private static func joined(_ hunks: [String]) -> String? {
        let text = hunks.filter { !$0.isEmpty }.joined(separator: "\n")
        return text.isEmpty ? nil : text
    }

    private static func jsonObject(_ raw: String) -> [String: Any]? {
        guard let data = raw.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func string(_ value: Any?) -> String? {
        value as? String
    }

    private static func lines(_ value: String?) -> [String] {
        guard let value, !value.isEmpty else { return [] }
        return value.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    private static func commonPrefix(_ old: [String], _ new: [String]) -> Int {
        var index = 0
        while index < old.count, index < new.count, old[index] == new[index] {
            index += 1
        }
        return index
    }

    private static func commonSuffix(_ old: [String], _ new: [String], prefix: Int) -> Int {
        var count = 0
        while count < old.count - prefix,
              count < new.count - prefix,
              old[old.count - 1 - count] == new[new.count - 1 - count] {
            count += 1
        }
        return count
    }
}

enum UnifiedDiff {
    static func looksLikeDiff(_ text: String) -> Bool {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let marked = lines.filter { line in
            line.hasPrefix("+") || line.hasPrefix("-") || line.hasPrefix("@@")
        }
        return marked.count >= 2
    }

    static func language(in text: String) -> String? {
        for line in text.split(separator: "\n") {
            if line.hasPrefix("+++ ") || line.hasPrefix("--- ") {
                let path = line.dropFirst(4).trimmingCharacters(in: .whitespaces)
                let cleaned = path.hasPrefix("b/") || path.hasPrefix("a/") ? String(path.dropFirst(2)) : path
                if let language = CodeLanguage.highlightName(forPath: cleaned) {
                    return language
                }
            }
        }
        return nil
    }
}
