import AppKit
import Foundation

enum DiffRendering {
    static func attributedLines(_ lines: [DiffDisplayLine], language: String?) -> [NSAttributedString] {
        let resolved = language
        let oldLines = highlightedLines(lines.filter(\.usesOldSource).map(\.code), language: resolved)
        let newLines = highlightedLines(lines.filter(\.usesNewSource).map(\.code), language: resolved)
        var oldIndex = 0
        var newIndex = 0
        return lines.map { line in
            rendered(line, oldLines: oldLines, newLines: newLines, oldIndex: &oldIndex, newIndex: &newIndex)
        }
    }

    static func attributed(_ diff: String, language: String?) -> NSAttributedString {
        let clipped = FileDiff.clipped(diff)
        let resolved = language ?? UnifiedDiff.language(in: clipped)
        let rows = clipped.split(separator: "\n", omittingEmptySubsequences: false).map(DiffLine.init)
        let oldLines = highlightedLines(rows.filter(\.usesOldSource).map(\.code), language: resolved)
        let newLines = highlightedLines(rows.filter(\.usesNewSource).map(\.code), language: resolved)
        let result = NSMutableAttributedString()
        var oldIndex = 0
        var newIndex = 0
        for (offset, row) in rows.enumerated() {
            if offset > 0 {
                result.append(NSAttributedString(string: "\n"))
            }
            result.append(rendered(row, oldLines: oldLines, newLines: newLines, oldIndex: &oldIndex, newIndex: &newIndex))
        }
        return result
    }

    private static func rendered(
        _ row: DiffDisplayLine,
        oldLines: [NSAttributedString],
        newLines: [NSAttributedString],
        oldIndex: inout Int,
        newIndex: inout Int
    ) -> NSAttributedString {
        let line = NSMutableAttributedString()
        line.append(NSAttributedString(string: row.prefix, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            .foregroundColor: prefixColor(row.kind),
        ]))
        if row.kind == .meta {
            line.append(NSAttributedString(string: row.code, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
                .foregroundColor: NSColor(Theme.diffMeta),
            ]))
        } else if row.kind == .remove, oldIndex < oldLines.count {
            line.append(oldLines[oldIndex])
            oldIndex += 1
        } else if row.kind == .add, newIndex < newLines.count {
            line.append(newLines[newIndex])
            newIndex += 1
        } else if row.kind == .context, oldIndex < oldLines.count, newIndex < newLines.count {
            line.append(newLines[newIndex])
            oldIndex += 1
            newIndex += 1
        } else {
            line.append(CodeHighlighter.plain(row.code))
        }
        return line
    }

    private static func prefixColor(_ kind: DiffDisplayLine.Kind) -> NSColor {
        switch kind {
        case .add: return NSColor(Theme.ok)
        case .remove: return NSColor(red: 0.937, green: 0.447, blue: 0.447, alpha: 1)
        default: return NSColor(Theme.muted)
        }
    }

    private static func rendered(
        _ row: DiffLine,
        oldLines: [NSAttributedString],
        newLines: [NSAttributedString],
        oldIndex: inout Int,
        newIndex: inout Int
    ) -> NSAttributedString {
        let line = NSMutableAttributedString()
        line.append(NSAttributedString(string: row.prefix, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            .foregroundColor: row.prefixColor,
        ]))
        if row.kind == .meta || row.kind == .plain {
            line.append(NSAttributedString(string: row.code, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
                .foregroundColor: row.kind == .meta ? NSColor(Theme.diffMeta) : NSColor(Theme.text),
            ]))
        } else if row.kind == .remove, oldIndex < oldLines.count {
            line.append(oldLines[oldIndex])
            oldIndex += 1
        } else if row.kind == .add, newIndex < newLines.count {
            line.append(newLines[newIndex])
            newIndex += 1
        } else if row.kind == .context, oldIndex < oldLines.count, newIndex < newLines.count {
            line.append(newLines[newIndex])
            oldIndex += 1
            newIndex += 1
        } else {
            line.append(CodeHighlighter.plain(row.code))
        }
        if let background = row.background {
            line.addAttribute(.backgroundColor, value: background, range: NSRange(location: 0, length: line.length))
        }
        return line
    }

    private static func highlightedLines(_ lines: [String], language: String?) -> [NSAttributedString] {
        guard !lines.isEmpty else { return [] }
        let highlighted = NSMutableAttributedString(attributedString: CodeHighlighter.attributed(lines.joined(separator: "\n"), language: language))
        highlighted.removeAttribute(.backgroundColor, range: NSRange(location: 0, length: highlighted.length))
        return splitLines(highlighted)
    }

    private static func splitLines(_ attributed: NSAttributedString) -> [NSAttributedString] {
        let text = attributed.string as NSString
        var lines: [NSAttributedString] = []
        var start = 0
        while start <= text.length {
            let remaining = NSRange(location: start, length: text.length - start)
            let newline = text.range(of: "\n", options: [], range: remaining)
            if newline.location == NSNotFound {
                lines.append(attributed.attributedSubstring(from: remaining))
                break
            }
            lines.append(attributed.attributedSubstring(from: NSRange(location: start, length: newline.location - start)))
            start = newline.location + 1
        }
        return lines
    }
}

private struct DiffLine {
    enum Kind {
        case add
        case remove
        case context
        case meta
        case plain
    }

    let kind: Kind
    let prefix: String
    let code: String

    init(_ raw: Substring) {
        let line = String(raw)
        if line.hasPrefix("+++") || line.hasPrefix("---") || line.hasPrefix("@@") || line.hasPrefix("diff ") || line.hasPrefix("index ") {
            kind = .meta
            prefix = ""
            code = line
        } else if line.hasPrefix("+") {
            kind = .add
            prefix = "+"
            code = String(line.dropFirst())
        } else if line.hasPrefix("-") {
            kind = .remove
            prefix = "-"
            code = String(line.dropFirst())
        } else if line.hasPrefix(" ") {
            kind = .context
            prefix = " "
            code = String(line.dropFirst())
        } else if line.hasPrefix("…") {
            kind = .meta
            prefix = ""
            code = line
        } else {
            kind = .plain
            prefix = ""
            code = line
        }
    }

    var usesOldSource: Bool { kind == .remove || kind == .context }
    var usesNewSource: Bool { kind == .add || kind == .context }

    var prefixColor: NSColor {
        switch kind {
        case .add: return NSColor(Theme.ok)
        case .remove: return NSColor(red: 0.937, green: 0.447, blue: 0.447, alpha: 1)
        default: return NSColor(Theme.muted)
        }
    }

    var background: NSColor? {
        switch kind {
        case .add: return NSColor(Theme.diffAdd)
        case .remove: return NSColor(Theme.diffRemove)
        default: return nil
        }
    }
}
