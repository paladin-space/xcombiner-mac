import AppKit
import Foundation

enum MessageLayout {
    static let horizontalPadding: CGFloat = 24
    static let verticalPadding: CGFloat = 9
    static let contentMaxWidth: CGFloat = 920
    static let userMaxWidth: CGFloat = 520
    static let assistantTextMaxWidth: CGFloat = 700
    static let userBubbleInsetX: CGFloat = 14
    static let userBubbleInsetY: CGFloat = 11
    static let avatarSize: CGFloat = 28
    static let avatarGap: CGFloat = 12
    static let headerHeight: CGFloat = 18
    static let headerGap: CGFloat = 5
    static let chipHeight: CGFloat = 28
    static let chipGap: CGFloat = 5
    static let bodyLineHeight: CGFloat = 22
    static let codeLineHeight: CGFloat = 18
    static let toolRowHeight: CGFloat = 24
    static let toolRowSpacing: CGFloat = 4
    static let toolToDiffSpacing: CGFloat = 8
    static let groupToAnswerSpacing: CGFloat = 16
    static let paragraphSpacing: CGFloat = 8
    static let listItemSpacing: CGFloat = 4
    static let diffHeaderHeight: CGFloat = 32
    static let diffLineHeight: CGFloat = 18
    static let diffMoreHeight: CGFloat = 28
    static let diffCornerRadius: CGFloat = 8
    static let inlineCodeRadius: CGFloat = 4
    static let inlineCodePadding: CGFloat = 4
    static let inlineCodeFontSize: CGFloat = 12.5

    static func contentWidth(for rowWidth: CGFloat) -> CGFloat {
        min(contentMaxWidth, max(0, rowWidth - horizontalPadding * 2))
    }

    static func userTextWidth(for rowWidth: CGFloat) -> CGFloat {
        max(40, min(userMaxWidth, contentWidth(for: rowWidth)) - userBubbleInsetX * 2)
    }

    static func assistantTextWidth(for rowWidth: CGFloat) -> CGFloat {
        max(40, min(assistantTextMaxWidth, contentWidth(for: rowWidth) - avatarSize - avatarGap))
    }

    static func toolTextWidth(for rowWidth: CGFloat) -> CGFloat {
        assistantTextWidth(for: rowWidth)
    }
}

@MainActor
enum MessageMetrics {
    static func height(
        for row: TranscriptItem,
        width: CGFloat,
        projectPath: String = "",
        previous: TranscriptItem? = nil,
        diffExpanded: Bool = false
    ) -> CGFloat {
        let top = topInset(for: row, previous: previous)
        let bottom = bottomInset(for: row)
        switch row {
        case .loadEarlier:
            return 32
        case .user(_, let text):
            return userHeight(text: text, width: width, projectPath: projectPath)
        case .paste(_, let text, let expanded):
            return pasteHeight(text: text, expanded: expanded, width: width, projectPath: projectPath)
        case .assistantText(_, let text, let header):
            return assistantHeight(text: text, header: header != nil, width: width, projectPath: projectPath, top: top, bottom: bottom)
        case .toolGroup(_, _, _, let header):
            return toolHeight(header: header != nil, top: top)
        case .toolCall(_, _, _, let header):
            return toolHeight(header: header != nil, top: top)
        case .toolDetail(_, let card):
            return detailHeight(card: card, width: width, top: top)
        case .edit(_, let card, _, _, let header):
            return diffCardHeight(card: card, header: header != nil, width: width, top: top, expanded: diffExpanded)
        case .editDiff(_, let card):
            return diffCardHeight(card: card, header: false, width: width, top: top, expanded: diffExpanded)
        case .notice(_, let text, let header), .failure(_, let text, let header):
            return assistantHeight(text: text, header: header != nil, width: width, projectPath: projectPath, top: top, bottom: bottom)
        case .live(let action, _, let showsHeader):
            return liveHeight(action: action, header: showsHeader, width: width)
        }
    }

    static func topInset(for row: TranscriptItem, previous: TranscriptItem?) -> CGFloat {
        guard let previous else { return MessageLayout.verticalPadding }
        if isToolRow(previous), isToolRow(row) { return MessageLayout.toolRowSpacing }
        if isToolRow(previous), isDiffRow(row) { return MessageLayout.toolToDiffSpacing }
        if isDiffRow(previous), isToolRow(row) { return MessageLayout.toolToDiffSpacing }
        if (isToolRow(previous) || isDiffRow(previous)), isAnswerRow(row) { return MessageLayout.groupToAnswerSpacing }
        return MessageLayout.verticalPadding
    }

    static func bottomInset(for row: TranscriptItem) -> CGFloat {
        if isToolRow(row) || isDiffRow(row) { return 0 }
        return MessageLayout.verticalPadding
    }

    static func isToolRow(_ row: TranscriptItem) -> Bool {
        switch row {
        case .toolGroup, .toolCall, .toolDetail: return true
        default: return false
        }
    }

    static func isDiffRow(_ row: TranscriptItem) -> Bool {
        switch row {
        case .edit, .editDiff: return true
        default: return false
        }
    }

    static func isAnswerRow(_ row: TranscriptItem) -> Bool {
        switch row {
        case .assistantText, .notice, .failure: return true
        default: return false
        }
    }

    static func pasteHeight(text: String, expanded: Bool, width: CGFloat, projectPath: String = "") -> CGFloat {
        var height = MessageLayout.verticalPadding * 2 + 28
        if expanded {
            height += 8
            height += MessageAttributedText.height(text, width: MessageLayout.assistantTextWidth(for: width), projectPath: projectPath)
        }
        return ceil(height)
    }

    static func compactHeight(text: String, header: Bool, width: CGFloat, inset: CGFloat = 0) -> CGFloat {
        toolHeight(header: header, top: MessageLayout.verticalPadding)
    }

    static func toolHeight(header: Bool, top: CGFloat) -> CGFloat {
        var height = top + MessageLayout.toolRowHeight
        if header {
            height += max(MessageLayout.headerHeight, MessageLayout.avatarSize) + MessageLayout.headerGap
        }
        return ceil(height)
    }

    static func detailHeight(card: ChatCard, width: CGFloat, top: CGFloat = MessageLayout.toolRowSpacing) -> CGFloat {
        let textWidth = MessageLayout.assistantTextWidth(for: width)
        let body = detailText(card)
        let textHeight = MessageAttributedText.plainHeight(body, width: textWidth, fontSize: 12, monospaced: true)
        return ceil(top + textHeight)
    }

    @MainActor
    static func diffHeight(card: ChatCard, width: CGFloat) -> CGFloat {
        diffCardHeight(card: card, header: false, width: width, top: MessageLayout.toolToDiffSpacing, expanded: false)
    }

    static func diffCardHeight(card: ChatCard, header: Bool, width: CGFloat, top: CGFloat, expanded: Bool) -> CGFloat {
        let lines = FileDiff.displayLines(for: card)
        let visible = FileDiff.visibleLines(lines, expanded: expanded)
        var height = top + MessageLayout.diffHeaderHeight
        if header {
            height += max(MessageLayout.headerHeight, MessageLayout.avatarSize) + MessageLayout.headerGap
        }
        if !visible.isEmpty {
            height += CGFloat(visible.count) * MessageLayout.diffLineHeight
        }
        if FileDiff.hiddenChangeCount(lines, expanded: expanded) > 0 {
            height += MessageLayout.diffMoreHeight
        }
        return ceil(height)
    }

    static func liveHeight(action: String, header: Bool, width: CGFloat) -> CGFloat {
        let textWidth = max(40, MessageLayout.assistantTextWidth(for: width) - 14)
        let textHeight = max(20, MessageAttributedText.plainHeight(action + "  00:00", width: textWidth, fontSize: 12.5))
        var height = MessageLayout.verticalPadding * 2 + textHeight
        if header {
            height += max(MessageLayout.headerHeight, MessageLayout.avatarSize) + MessageLayout.headerGap
        }
        return ceil(height)
    }

    static func detailText(_ card: ChatCard) -> String {
        var parts: [String] = []
        if !card.input.isEmpty { parts.append(card.input) }
        if !card.output.isEmpty { parts.append(card.output) }
        if parts.isEmpty { parts.append(card.detail) }
        return parts.joined(separator: "\n\n")
    }

    static func userBubble(text: String, width: CGFloat, projectPath: String = "") -> UserBubbleLayout {
        let maxTextWidth = MessageLayout.userTextWidth(for: width)
        let fitted = MessageAttributedText.fittedSize(text, maxWidth: maxTextWidth, projectPath: projectPath)
        return UserBubbleLayout(
            textWidth: min(maxTextWidth, max(1, fitted.width)),
            textHeight: max(18, fitted.height)
        )
    }

    static func userHeight(text: String, width: CGFloat, projectPath: String = "") -> CGFloat {
        let bubble = userBubble(text: text, width: width, projectPath: projectPath)
        return MessageLayout.verticalPadding * 2 + bubble.bubbleHeight
    }

    static func assistantHeight(
        text: String,
        header: Bool,
        width: CGFloat,
        projectPath: String = "",
        top: CGFloat = MessageLayout.verticalPadding,
        bottom: CGFloat = MessageLayout.verticalPadding
    ) -> CGFloat {
        var height = top + bottom
        if header {
            height += max(MessageLayout.headerHeight, MessageLayout.avatarSize)
        }
        if !text.isEmpty {
            if header { height += MessageLayout.headerGap }
            height += MessageAttributedText.height(text, width: MessageLayout.assistantTextWidth(for: width), projectPath: projectPath)
        }
        return ceil(height)
    }
}

struct UserBubbleLayout: Equatable {
    var textWidth: CGFloat
    var textHeight: CGFloat

    var bubbleWidth: CGFloat { textWidth + MessageLayout.userBubbleInsetX * 2 }
    var bubbleHeight: CGFloat { textHeight + MessageLayout.userBubbleInsetY * 2 }
}

enum MessageAttributedText {
    static func make(_ text: String, projectPath: String = "") -> NSAttributedString {
        AttributedTextCache.shared.attributed(for: text, projectPath: projectPath)
    }

    static func makeDiff(_ card: ChatCard) -> NSAttributedString {
        AttributedTextCache.shared.diff(for: card)
    }

    static func render(_ text: String, projectPath: String = "") -> NSAttributedString {
        let result = NSMutableAttributedString()
        let blocks = MarkdownCache.blocks(for: text)
        for (index, block) in blocks.enumerated() {
            result.append(renderBlock(block, projectPath: projectPath))
            if index < blocks.count - 1, !result.string.hasSuffix("\n") {
                result.append(NSAttributedString(string: "\n"))
            }
        }
        return result
    }

    @MainActor
    static func height(_ text: String, width: CGFloat, projectPath: String = "") -> CGFloat {
        guard !text.isEmpty, width > 1 else { return 0 }
        return AttributedTextCache.shared.height(for: text, width: width, projectPath: projectPath)
    }

    @MainActor
    static func diffHeight(_ card: ChatCard, width: CGFloat) -> CGFloat {
        guard width > 1 else { return 0 }
        return AttributedTextCache.shared.diffHeight(for: card, width: width)
    }

    @MainActor
    static func fittedSize(_ text: String, maxWidth: CGFloat, projectPath: String = "") -> NSSize {
        guard !text.isEmpty, maxWidth > 1 else { return NSSize(width: 1, height: 18) }
        return MessageTextProbe.fittedSize(of: make(text, projectPath: projectPath), maxWidth: maxWidth)
    }

    @MainActor
    static func plainHeight(_ text: String, width: CGFloat, fontSize: CGFloat, monospaced: Bool = false) -> CGFloat {
        guard !text.isEmpty, width > 1 else { return 0 }
        let font = monospaced
            ? NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
            : NSFont.systemFont(ofSize: fontSize)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        let attributed = NSAttributedString(string: text, attributes: [
            .font: font,
            .paragraphStyle: style,
        ])
        return MessageTextProbe.height(of: attributed, width: width)
    }

    private static func renderBlock(_ block: MarkdownBlock, projectPath: String) -> NSAttributedString {
        switch block {
        case .heading(let level, let text):
            let font = headingFont(level)
            return inline(
                text,
                font: font,
                color: NSColor(Theme.text),
                spacingAfter: 6,
                lineHeight: max(MessageLayout.bodyLineHeight, font.pointSize + 6),
                projectPath: projectPath
            )
        case .paragraph(let text):
            return inline(text, font: bodyFont, color: NSColor(Theme.chatText), spacingAfter: MessageLayout.paragraphSpacing, projectPath: projectPath)
        case .list(let items):
            return list(items, projectPath: projectPath)
        case .quote(let paragraphs):
            return quote(paragraphs, projectPath: projectPath)
        case .code(let language, let code):
            return codeBlock(code, language: language)
        case .table(let table):
            return renderTable(table)
        case .image(let alt, let source):
            return imageBlock(alt: alt, source: source, projectPath: projectPath)
        case .rule:
            return ruleBlock()
        }
    }

    private static func list(_ items: [MarkdownListItem], projectPath: String) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for (index, item) in items.enumerated() {
            if index > 0 {
                result.append(NSAttributedString(string: "\n", attributes: [
                    .font: bodyFont,
                ]))
            }
            let indent = 24 + CGFloat(item.depth) * 18
            let style = listStyle(indent: indent)
            let line = NSMutableAttributedString(string: "\(marker(for: item))\t", attributes: [
                .font: bodyFont,
                .foregroundColor: NSColor(Theme.chatText),
            ])
            line.append(inline(item.text, font: bodyFont, color: NSColor(Theme.chatText), spacingAfter: MessageLayout.listItemSpacing, projectPath: projectPath))
            line.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: line.length))
            result.append(line)
        }
        return result
    }

    private static func marker(for item: MarkdownListItem) -> String {
        if let checked = item.checked {
            return checked ? "☑" : "☐"
        }
        if item.ordered {
            return "\(item.ordinal)."
        }
        switch item.depth {
        case 0: return "•"
        case 1: return "◦"
        default: return "▪"
        }
    }

    private static func listStyle(indent: CGFloat) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = MessageLayout.bodyLineHeight
        style.paragraphSpacing = MessageLayout.listItemSpacing
        style.firstLineHeadIndent = CGFloat(indent - 24)
        style.headIndent = indent
        style.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
        style.defaultTabInterval = indent
        style.lineBreakMode = .byWordWrapping
        return style
    }

    private static func imageBlock(alt: String, source: String, projectPath: String) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: MarkdownImage.attachment(
            source: source,
            alt: alt,
            projectPath: projectPath
        ))
        let style = paragraphStyle(spacingAfter: 8, indent: 0, lineHeight: MessageLayout.bodyLineHeight)
        result.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: result.length))
        return result
    }

    private static func ruleBlock() -> NSAttributedString {
        let attachment = NSTextAttachment()
        let image = NSImage(size: NSSize(width: MarkdownImage.maxWidth, height: 12), flipped: false) { rect in
            NSColor(Theme.stroke).setFill()
            NSRect(x: 0, y: 5, width: rect.width, height: 1).fill()
            return true
        }
        attachment.image = image
        attachment.bounds = CGRect(x: 0, y: 0, width: MarkdownImage.maxWidth, height: 12)
        let result = NSMutableAttributedString(attachment: attachment)
        let style = paragraphStyle(spacingAfter: 8, indent: 0, lineHeight: 12)
        result.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: result.length))
        return result
    }

    private static func quote(_ paragraphs: [String], projectPath: String) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for (index, paragraph) in paragraphs.enumerated() {
            if index > 0 { result.append(NSAttributedString(string: "\n")) }
            result.append(inline(paragraph, font: bodyFont, color: NSColor(Theme.chatText), spacingAfter: 6, indent: 12, projectPath: projectPath))
        }
        return result
    }

    static func codeBlock(_ code: String, language: String?) -> NSAttributedString {
        let block = NSTextBlock()
        block.backgroundColor = NSColor(Theme.codeBlock)
        block.setBorderColor(NSColor(Theme.stroke))
        block.setWidth(1, type: .absoluteValueType, for: .border)
        block.setWidth(10, type: .absoluteValueType, for: .padding)
        block.setContentWidth(100, type: .percentageValueType)
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = MessageLayout.codeLineHeight
        style.paragraphSpacing = 8
        style.lineBreakMode = .byWordWrapping
        style.textBlocks = [block]
        let highlighted = highlightedCode(code, language: language)
        let result = NSMutableAttributedString(attributedString: highlighted)
        if !result.string.hasSuffix("\n") {
            result.append(NSAttributedString(string: "\n", attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
                .foregroundColor: NSColor(Theme.text),
            ]))
        }
        result.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: result.length))
        if !isDiffCode(code, language: language) {
            result.removeAttribute(.backgroundColor, range: NSRange(location: 0, length: result.length))
        }
        return result
    }

    static func diffBlock(_ card: ChatCard) -> NSAttributedString {
        let text = FileDiff.unified(for: card) ?? ""
        return diffBlock(text, language: FileDiff.language(for: card))
    }

    static func diffBlock(_ diff: String, language: String?) -> NSAttributedString {
        let block = NSTextBlock()
        block.backgroundColor = NSColor(Theme.codeBlock)
        block.setBorderColor(NSColor(Theme.stroke))
        block.setWidth(1, type: .absoluteValueType, for: .border)
        block.setWidth(10, type: .absoluteValueType, for: .padding)
        block.setContentWidth(100, type: .percentageValueType)
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = MessageLayout.codeLineHeight
        style.paragraphSpacing = 8
        style.lineBreakMode = .byWordWrapping
        style.textBlocks = [block]
        let result = NSMutableAttributedString(attributedString: DiffRendering.attributed(diff, language: language))
        if result.length == 0 {
            result.append(CodeHighlighter.plain(" "))
        }
        if !result.string.hasSuffix("\n") {
            result.append(NSAttributedString(string: "\n"))
        }
        result.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: result.length))
        return result
    }

    private static func highlightedCode(_ code: String, language: String?) -> NSAttributedString {
        if isDiffCode(code, language: language) {
            return DiffRendering.attributed(code, language: UnifiedDiff.language(in: code))
        }
        return CodeHighlighter.attributed(code, language: language)
    }

    private static func isDiffCode(_ code: String, language: String?) -> Bool {
        CodeLanguage.isDiffFence(language) || (language == nil && UnifiedDiff.looksLikeDiff(code))
    }

    private static func inline(
        _ text: String,
        font: NSFont,
        color: NSColor,
        spacingAfter: CGFloat,
        indent: CGFloat = 0,
        lineHeight: CGFloat = MessageLayout.bodyLineHeight,
        projectPath: String = ""
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for part in inlineParts(text) {
            switch part {
            case .text(let value):
                result.append(parsedInline(value, font: font, color: color))
            case .image(let alt, let source):
                result.append(MarkdownImage.attachment(source: source, alt: alt, projectPath: projectPath))
            }
        }
        let style = paragraphStyle(spacingAfter: spacingAfter, indent: indent, lineHeight: lineHeight)
        result.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: result.length))
        return result
    }

    private static func parsedInline(_ text: String, font: NSFont, color: NSColor) -> NSAttributedString {
        let parsed = (try? AttributedString(
            markdown: text,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
        let result = NSMutableAttributedString()
        for run in parsed.runs {
            let slice = String(parsed[run.range].characters)
            let isCode = run.inlinePresentationIntent?.contains(.code) == true
            let start = result.length
            result.append(NSAttributedString(string: slice, attributes: attributes(
                for: run.inlinePresentationIntent,
                baseFont: font,
                color: color
            )))
            if isCode, result.length > start {
                if start > 0 {
                    result.addAttribute(.kern, value: MessageLayout.inlineCodePadding, range: NSRange(location: start - 1, length: 1))
                }
                result.addAttribute(.kern, value: MessageLayout.inlineCodePadding, range: NSRange(location: result.length - 1, length: 1))
            }
        }
        return result
    }

    private static let inlineImageRegex = try! NSRegularExpression(
        pattern: #"!\[([^\]]*)\]\(([^)\s]+)(?:\s+"[^"]*")?\)"#
    )

    private enum InlinePart {
        case text(String)
        case image(alt: String, source: String)
    }

    private static func inlineParts(_ text: String) -> [InlinePart] {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = inlineImageRegex.matches(in: text, range: range)
        guard !matches.isEmpty else { return [.text(text)] }
        var parts: [InlinePart] = []
        var cursor = text.startIndex
        for match in matches {
            guard let full = Range(match.range, in: text),
                  let altRange = Range(match.range(at: 1), in: text),
                  let sourceRange = Range(match.range(at: 2), in: text) else { continue }
            if cursor < full.lowerBound {
                parts.append(.text(String(text[cursor..<full.lowerBound])))
            }
            parts.append(.image(alt: String(text[altRange]), source: String(text[sourceRange])))
            cursor = full.upperBound
        }
        if cursor < text.endIndex {
            parts.append(.text(String(text[cursor...])))
        }
        return parts
    }

    private static func attributes(
        for intent: InlinePresentationIntent?,
        baseFont: NSFont,
        color: NSColor
    ) -> [NSAttributedString.Key: Any] {
        var font = baseFont
        var attributes: [NSAttributedString.Key: Any]
        if intent?.contains(.code) == true {
            font = NSFont.monospacedSystemFont(ofSize: MessageLayout.inlineCodeFontSize, weight: .regular)
            attributes = [
                .font: font,
                .foregroundColor: color,
                .inlineCode: true,
            ]
            return attributes
        } else {
            if intent?.contains(.stronglyEmphasized) == true {
                font = NSFont.systemFont(ofSize: baseFont.pointSize, weight: .semibold)
            }
            if intent?.contains(.emphasized) == true {
                font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
            }
        }
        attributes = [
            .font: font,
            .foregroundColor: color,
        ]
        return attributes
    }

    private static func paragraphStyle(
        spacingAfter: CGFloat,
        indent: CGFloat = 0,
        lineHeight: CGFloat = MessageLayout.bodyLineHeight
    ) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = lineHeight
        style.paragraphSpacing = spacingAfter
        style.firstLineHeadIndent = indent
        style.headIndent = indent
        style.lineBreakMode = .byWordWrapping
        return style
    }

    private static func renderTable(_ table: MarkdownTable) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let textTable = NSTextTable()
        textTable.numberOfColumns = max(table.headers.count, 1)
        textTable.collapsesBorders = true
        textTable.layoutAlgorithm = .automaticLayoutAlgorithm
        textTable.setContentWidth(100, type: .percentageValueType)
        appendTableRow(
            table.headers,
            alignments: table.alignments,
            row: 0,
            header: true,
            table: textTable,
            into: result
        )
        for (index, row) in table.rows.enumerated() {
            appendTableRow(
                row,
                alignments: table.alignments,
                row: index + 1,
                header: false,
                table: textTable,
                into: result
            )
        }
        return result
    }

    private static func appendTableRow(
        _ cells: [String],
        alignments: [MarkdownColumnAlignment],
        row: Int,
        header: Bool,
        table: NSTextTable,
        into result: NSMutableAttributedString
    ) {
        for column in cells.indices {
            let block = NSTextTableBlock(
                table: table,
                startingRow: row,
                rowSpan: 1,
                startingColumn: column,
                columnSpan: 1
            )
            block.backgroundColor = NSColor(header ? Theme.card : Theme.codeBlock)
            block.setBorderColor(NSColor(Theme.stroke))
            block.setWidth(1, type: .absoluteValueType, for: .border)
            block.setWidth(8, type: .absoluteValueType, for: .padding)
            let font = header
                ? NSFont.systemFont(ofSize: 12.5, weight: .semibold)
                : NSFont.systemFont(ofSize: 12.5)
            let cell = NSMutableAttributedString(attributedString: inline(
                cells[column],
                font: font,
                color: NSColor(header ? Theme.text : Theme.chatText),
                spacingAfter: 0,
                projectPath: ""
            ))
            if cell.length == 0 {
                cell.append(NSAttributedString(string: " ", attributes: [
                    .font: font,
                    .foregroundColor: NSColor(Theme.chatText),
                ]))
            }
            let style = NSMutableParagraphStyle()
            style.minimumLineHeight = MessageLayout.bodyLineHeight
            style.lineBreakMode = .byWordWrapping
            style.textBlocks = [block]
            style.alignment = textAlignment(alignments.indices.contains(column) ? alignments[column] : .leading)
            cell.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: cell.length))
            cell.append(NSAttributedString(string: "\n", attributes: [
                .font: font,
                .paragraphStyle: style,
            ]))
            result.append(cell)
        }
    }

    private static func textAlignment(_ alignment: MarkdownColumnAlignment) -> NSTextAlignment {
        switch alignment {
        case .leading: return .left
        case .center: return .center
        case .trailing: return .right
        }
    }

    private static var bodyFont: NSFont { NSFont.systemFont(ofSize: 13.5) }

    private static func headingFont(_ level: Int) -> NSFont {
        switch level {
        case 1: return NSFont.systemFont(ofSize: 18, weight: .semibold)
        case 2: return NSFont.systemFont(ofSize: 16, weight: .semibold)
        case 3: return NSFont.systemFont(ofSize: 14.5, weight: .semibold)
        default: return NSFont.systemFont(ofSize: 13.5, weight: .semibold)
        }
    }
}

final class AttributedTextCache: @unchecked Sendable {
    static let shared = AttributedTextCache()

    private var attributed: [String: NSAttributedString] = [:]
    private var diffs: [String: NSAttributedString] = [:]
    private var heights: [String: CGFloat] = [:]
    private let lock = NSLock()

    func attributed(for text: String, projectPath: String = "") -> NSAttributedString {
        let key = projectPath + "|" + text
        lock.lock()
        if let cached = attributed[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        let rendered = MessageAttributedText.render(text, projectPath: projectPath)
        lock.lock()
        if attributed.count > 300 {
            attributed.removeAll(keepingCapacity: true)
            heights.removeAll(keepingCapacity: true)
        }
        attributed[key] = rendered
        lock.unlock()
        return rendered
    }

    func invalidateText() {
        lock.lock()
        attributed.removeAll(keepingCapacity: true)
        heights.removeAll(keepingCapacity: true)
        lock.unlock()
    }

    func diff(for card: ChatCard) -> NSAttributedString {
        let key = diffKey(card)
        lock.lock()
        if let cached = diffs[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        let rendered = MessageAttributedText.diffBlock(card)
        lock.lock()
        if diffs.count > 200 {
            diffs.removeAll(keepingCapacity: true)
        }
        diffs[key] = rendered
        lock.unlock()
        return rendered
    }

    @MainActor
    func height(for text: String, width: CGFloat, projectPath: String = "") -> CGFloat {
        let key = "\(Int(width.rounded()))|\(projectPath)|\(text)"
        lock.lock()
        if let cached = heights[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        let measured = MessageTextProbe.height(of: attributed(for: text, projectPath: projectPath), width: width)
        lock.lock()
        heights[key] = measured
        lock.unlock()
        return measured
    }

    @MainActor
    func diffHeight(for card: ChatCard, width: CGFloat) -> CGFloat {
        let key = "diff|\(Int(width.rounded()))|\(diffKey(card))"
        lock.lock()
        if let cached = heights[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        let measured = MessageTextProbe.height(of: diff(for: card), width: width)
        lock.lock()
        heights[key] = measured
        lock.unlock()
        return measured
    }

    private func diffKey(_ card: ChatCard) -> String {
        "\(card.id)|\(card.filePath ?? "")|\(card.input)"
    }
}

@MainActor
enum MessageTextProbe {
    private static let textView: NSTextView = {
        let view = NSTextView()
        view.isEditable = false
        view.isSelectable = false
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.replaceLayoutManager(InlineCodeLayoutManager())
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.textContainer?.widthTracksTextView = false
        view.textContainer?.heightTracksTextView = false
        return view
    }()

    static func height(of attributed: NSAttributedString, width: CGFloat) -> CGFloat {
        textView.textContainer?.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        textView.textStorage?.setAttributedString(attributed)
        guard let container = textView.textContainer, let manager = textView.layoutManager else {
            return 18
        }
        manager.ensureLayout(for: container)
        return max(18, ceil(manager.usedRect(for: container).height))
    }

    static func fittedSize(of attributed: NSAttributedString, maxWidth: CGFloat) -> NSSize {
        textView.textContainer?.containerSize = NSSize(width: maxWidth, height: .greatestFiniteMagnitude)
        textView.textStorage?.setAttributedString(attributed)
        guard let container = textView.textContainer, let manager = textView.layoutManager else {
            return NSSize(width: maxWidth, height: 18)
        }
        manager.ensureLayout(for: container)
        let used = manager.usedRect(for: container)
        return NSSize(
            width: min(maxWidth, max(1, ceil(used.width))),
            height: max(18, ceil(used.height))
        )
    }
}

extension NSAttributedString.Key {
    static let inlineCode = NSAttributedString.Key("xcombiner.inlineCode")
}

final class InlineCodeLayoutManager: NSLayoutManager {
    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage else { return }
        let characterRange = self.characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        storage.enumerateAttribute(.inlineCode, in: characterRange) { value, range, _ in
            guard value as? Bool == true else { return }
            let glyphRange = self.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            self.enumerateLineFragments(forGlyphRange: glyphRange) { _, _, container, lineGlyphRange, _ in
                let intersection = NSIntersectionRange(glyphRange, lineGlyphRange)
                guard intersection.length > 0 else { return }
                var rect = self.boundingRect(forGlyphRange: intersection, in: container)
                rect.origin.x += origin.x - MessageLayout.inlineCodePadding
                rect.origin.y += origin.y + 1
                rect.size.width += MessageLayout.inlineCodePadding * 2
                rect.size.height = max(14, rect.size.height - 2)
                let path = NSBezierPath(roundedRect: rect, xRadius: MessageLayout.inlineCodeRadius, yRadius: MessageLayout.inlineCodeRadius)
                NSColor(Theme.codeBlock).setFill()
                path.fill()
            }
        }
    }
}
