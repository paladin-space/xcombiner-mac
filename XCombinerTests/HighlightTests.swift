import AppKit
import Foundation
import Testing
@testable import XCombiner

struct HighlightTests {
    @Test func mapsFenceAliasesAndFileExtensions() {
        #expect(CodeLanguage.highlightName(forFence: "ts") == "typescript")
        #expect(CodeLanguage.highlightName(forFence: "py") == "python")
        #expect(CodeLanguage.highlightName(forPath: "Sources/App.swift") == "swift")
        #expect(CodeLanguage.highlightName(forPath: "api/refunds.ts") == "typescript")
        #expect(CodeLanguage.isDiffFence("patch"))
    }

    @Test func buildsUnifiedDiffFromEditInput() {
        let card = ChatCard(
            kind: .edit,
            title: "Edit",
            detail: "App.swift",
            toolUseId: "t1",
            input: #"{"file_path":"App.swift","old_string":"let a = 1\nlet b = 2","new_string":"let a = 1\nlet b = 3"}"#,
            filePath: "App.swift",
            additions: 1,
            deletions: 1
        )
        #expect(FileDiff.unified(for: card) == " let a = 1\n-let b = 2\n+let b = 3")
        #expect(FileDiff.language(for: card) == "swift")
        #expect(FileDiff.counts(for: card) == (1, 1))
    }

    @Test func countsMatchUnifiedDiffWhenCardTotalsDiffer() {
        let card = ChatCard(
            kind: .edit,
            title: "Edit",
            detail: "App.swift",
            input: #"{"file_path":"App.swift","old_string":"keep\nold\nkeep","new_string":"keep\nnew\nkeep"}"#,
            filePath: "App.swift",
            additions: 3,
            deletions: 3
        )
        #expect(FileDiff.counts(for: card) == (1, 1))
        let lines = FileDiff.displayLines(for: card)
        #expect(lines.map(\.oldNumber) == [1, 2, nil, 3])
        #expect(lines.map(\.newNumber) == [1, nil, 2, 3])
    }

    @Test func hidesOverflowChangesBehindShowMore() {
        let old = (1...90).map { "line \($0)" }.joined(separator: "\n")
        let new = (1...90).map { "changed \($0)" }.joined(separator: "\n")
        let card = ChatCard(
            kind: .edit,
            title: "Edit",
            detail: "Notes.md",
            input: "{\"file_path\":\"Notes.md\",\"old_string\":\(json(old)),\"new_string\":\(json(new))}",
            filePath: "Notes.md"
        )
        let lines = FileDiff.displayLines(for: card)
        #expect(lines.count > FileDiff.visibleLineLimit)
        #expect(FileDiff.visibleLines(lines, expanded: false).count == FileDiff.visibleLineLimit)
        #expect(FileDiff.hiddenChangeCount(lines, expanded: false) > 0)
        #expect(FileDiff.hiddenChangeCount(lines, expanded: true) == 0)
    }

    private func json(_ value: String) -> String {
        let data = try! JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])
        return String(data: data, encoding: .utf8)!
    }

    @Test func buildsWriteDiffAsAdditions() {
        let card = ChatCard(
            kind: .edit,
            title: "Write",
            detail: "Notes.md",
            input: #"{"file_path":"Notes.md","content":"hello\nworld"}"#,
            filePath: "Notes.md"
        )
        #expect(FileDiff.unified(for: card) == "+hello\n+world")
    }

    @Test func showsDiffRowsForEdits() {
        let rows = TranscriptGrouping.build(
            messages: [
                ChatMessage(id: "a", role: "assistant", text: "", cards: [
                    ChatCard(
                        kind: .edit,
                        title: "Edit",
                        detail: "/tmp/project/App.swift",
                        toolUseId: "t3",
                        input: #"{"file_path":"/tmp/project/App.swift","old_string":"print(1)","new_string":"print(2)"}"#,
                        filePath: "/tmp/project/App.swift",
                        additions: 1,
                        deletions: 1
                    ),
                ]),
            ],
            liveText: "",
            canLoadEarlier: false,
            isWorking: false,
            turnStartedAt: nil,
            style: .compact,
            projectPath: "/tmp/project",
            expandedGroups: [],
            expandedCalls: [],
            expandedPastes: []
        )
        #expect(rows.contains { if case .edit(_, let card, _, _, _) = $0 { return card.id == "t3" } else { return false } })
        #expect(!rows.contains { if case .editDiff = $0 { return true } else { return false } })
    }

    @Test @MainActor func highlightsKnownLanguageWithMoreThanOneColor() {
        let rendered = MessageAttributedText.make("```swift\nlet answer = 42\n```")
        #expect(uniqueForegroundCount(rendered) > 1)
        let style = rendered.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        #expect(style?.textBlocks.first?.backgroundColor == NSColor(Theme.codeBlock))
    }

    @Test @MainActor func colorsAddedAndRemovedDiffLines() {
        let rendered = DiffRendering.attributed("-let a = 1\n+let a = 2", language: "swift")
        let removeIndex = rendered.string.distance(from: rendered.string.startIndex, to: rendered.string.range(of: "-")!.lowerBound)
        let addIndex = rendered.string.distance(from: rendered.string.startIndex, to: rendered.string.range(of: "+")!.lowerBound)
        #expect(rendered.attribute(.backgroundColor, at: removeIndex, effectiveRange: nil) as? NSColor == NSColor(Theme.diffRemove))
        #expect(rendered.attribute(.backgroundColor, at: addIndex, effectiveRange: nil) as? NSColor == NSColor(Theme.diffAdd))
    }

    @Test @MainActor func keepsDiffLineColorsInMarkdownFences() {
        let rendered = MessageAttributedText.make("```diff\n-let a = 1\n+let a = 2\n```")
        let addIndex = rendered.string.distance(from: rendered.string.startIndex, to: rendered.string.range(of: "+")!.lowerBound)
        #expect(rendered.attribute(.backgroundColor, at: addIndex, effectiveRange: nil) as? NSColor == NSColor(Theme.diffAdd))
    }

    private func uniqueForegroundCount(_ rendered: NSAttributedString) -> Int {
        var colors = Set<String>()
        rendered.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: rendered.length)) { value, _, _ in
            guard let color = value as? NSColor else { return }
            colors.insert(color.description)
        }
        return colors.count
    }
}
