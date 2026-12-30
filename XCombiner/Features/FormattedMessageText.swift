import AppKit
import SwiftUI

struct FormattedMessageText: View {
    let text: String
    var projectPath: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(MarkdownCache.blocks(for: text).enumerated()), id: \.offset) { index, block in
                blockView(block)
                    .padding(.bottom, index == MarkdownCache.blocks(for: text).count - 1 ? 0 : paragraphSpacing(after: block))
            }
        }
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            inlineText(text, size: headingSize(level), weight: .semibold, color: Theme.text)
                .padding(.top, level <= 2 ? 4 : 2)
        case .paragraph(let text):
            inlineText(text)
        case .list(let items):
            listView(items)
        case .quote(let paragraphs):
            quoteView(paragraphs)
        case .code(let language, let code):
            Text(AttributedString(MessageAttributedText.codeBlock(code, language: language)))
                .textSelection(.enabled)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.codeBlock)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke))
                .clipShape(RoundedRectangle(cornerRadius: 8))
        case .table(let table):
            tableView(table)
        case .image(let alt, let source):
            imageView(alt: alt, source: source)
        case .rule:
            Rectangle()
                .fill(Theme.stroke)
                .frame(height: 1)
                .padding(.vertical, 6)
        }
    }

    private func tableView(_ table: MarkdownTable) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(Array(table.headers.enumerated()), id: \.offset) { index, header in
                    tableCell(header, header: true, alignment: alignment(table, index))
                }
            }
            ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { index, cell in
                        tableCell(cell, header: false, alignment: alignment(table, index))
                    }
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func tableCell(_ text: String, header: Bool, alignment: Alignment) -> some View {
        inlineText(
            text.isEmpty ? " " : text,
            size: 12.5,
            weight: header ? .semibold : .regular,
            color: header ? Theme.text : Theme.chatText
        )
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: alignment)
        .background(header ? Theme.card : Theme.codeBlock)
        .overlay(Rectangle().stroke(Theme.stroke, lineWidth: 0.5))
    }

    private func alignment(_ table: MarkdownTable, _ index: Int) -> Alignment {
        guard table.alignments.indices.contains(index) else { return .leading }
        switch table.alignments[index] {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private func listView(_ items: [MarkdownListItem]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(marker(for: item))
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.chatText)
                        .frame(width: 18, alignment: .trailing)
                    inlineText(item.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, CGFloat(item.depth) * 18)
            }
        }
    }

    private func marker(for item: MarkdownListItem) -> String {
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

    @ViewBuilder
    private func imageView(alt: String, source: String) -> some View {
        if let image = MarkdownImage.image(source: source, projectPath: projectPath) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: MarkdownImage.maxWidth, maxHeight: MarkdownImage.maxHeight, alignment: .leading)
        } else if let url = MarkdownImage.resolvedURL(source: source, projectPath: projectPath),
                  url.scheme == "http" || url.scheme == "https" {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFit()
                default:
                    Text(alt.isEmpty ? source : alt)
                        .foregroundStyle(Theme.muted)
                }
            }
            .frame(maxWidth: MarkdownImage.maxWidth, maxHeight: MarkdownImage.maxHeight, alignment: .leading)
        } else {
            Text(alt.isEmpty ? source : alt)
                .foregroundStyle(Theme.muted)
        }
    }

    private func quoteView(_ paragraphs: [String]) -> some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Theme.claude.opacity(0.55))
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    inlineText(paragraph)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func inlineText(
        _ text: String,
        size: CGFloat = 13.5,
        weight: Font.Weight = .regular,
        color: Color = Theme.chatText
    ) -> some View {
        Text(attributed(text, size: size, weight: weight, color: color))
            .lineSpacing(6)
            .textSelection(.enabled)
    }

    private func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: return 18
        case 2: return 16
        case 3: return 14.5
        default: return 13.5
        }
    }

    private func paragraphSpacing(after block: MarkdownBlock) -> CGFloat {
        switch block {
        case .list: return 4
        default: return 8
        }
    }

    private func attributed(_ text: String, size: CGFloat, weight: Font.Weight, color: Color) -> AttributedString {
        var parsed = (try? AttributedString(
            markdown: text,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
        parsed.font = .system(size: size, weight: weight)
        parsed.foregroundColor = color
        for run in parsed.runs {
            guard run.inlinePresentationIntent?.contains(.code) == true else { continue }
            parsed[run.range].font = .system(size: max(11, size - 1), design: .monospaced)
            parsed[run.range].backgroundColor = Theme.codeBlock
        }
        return parsed
    }
}
