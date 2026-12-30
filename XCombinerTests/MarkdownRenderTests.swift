import AppKit
import Foundation
import Testing
@testable import XCombiner

struct MarkdownRenderTests {
    @Test func parsesNestedListsAndTasks() {
        let source = """
        - First item
        - Second item
          - Nested item
            - Deeper nested item
        - Third item

        1. Install the dependencies
        2. Run the tests
        3. Open a pull request

        - [x] Render headings
        - [x] Render code blocks
        - [ ] Render math (not tested here)
        """
        #expect(MarkdownBlocks.parse(source) == [
            .list([
                MarkdownListItem(text: "First item", depth: 0, ordered: false, ordinal: 0, checked: nil),
                MarkdownListItem(text: "Second item", depth: 0, ordered: false, ordinal: 0, checked: nil),
                MarkdownListItem(text: "Nested item", depth: 1, ordered: false, ordinal: 0, checked: nil),
                MarkdownListItem(text: "Deeper nested item", depth: 2, ordered: false, ordinal: 0, checked: nil),
                MarkdownListItem(text: "Third item", depth: 0, ordered: false, ordinal: 0, checked: nil),
            ]),
            .list([
                MarkdownListItem(text: "Install the dependencies", depth: 0, ordered: true, ordinal: 1, checked: nil),
                MarkdownListItem(text: "Run the tests", depth: 0, ordered: true, ordinal: 2, checked: nil),
                MarkdownListItem(text: "Open a pull request", depth: 0, ordered: true, ordinal: 3, checked: nil),
            ]),
            .list([
                MarkdownListItem(text: "Render headings", depth: 0, ordered: false, ordinal: 0, checked: true),
                MarkdownListItem(text: "Render code blocks", depth: 0, ordered: false, ordinal: 0, checked: true),
                MarkdownListItem(text: "Render math (not tested here)", depth: 0, ordered: false, ordinal: 0, checked: false),
            ]),
        ])
    }

    @Test func parsesRulesAndImages() {
        let blocks = MarkdownBlocks.parse("Intro\n\n---\n\n![Chart](plots/chart.png)\n\nAfter")
        #expect(blocks == [
            .paragraph("Intro"),
            .rule,
            .image(alt: "Chart", source: "plots/chart.png"),
            .paragraph("After"),
        ])
    }

    @Test @MainActor func rendersTaskMarkersAndRule() {
        let rendered = MessageAttributedText.make("- [x] Done\n- [ ] Todo\n\n---")
        #expect(rendered.string.contains("☑"))
        #expect(rendered.string.contains("☐"))
        #expect(rendered.containsAttachments)
    }

    @Test @MainActor func usesBodySpacingAndBulletColor() {
        let paragraphs = MessageAttributedText.make("First paragraph.\n\nSecond paragraph.")
        let paragraphStyle = paragraphs.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        #expect(paragraphStyle?.paragraphSpacing == MessageLayout.paragraphSpacing)

        let list = MessageAttributedText.make("- One\n- Two")
        let listStyle = list.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        #expect(listStyle?.paragraphSpacing == MessageLayout.listItemSpacing)
        #expect(list.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == NSColor(Theme.chatText))

        let code = MessageAttributedText.make("Use `value` here")
        let codeRange = (code.string as NSString).range(of: "value")
        #expect(code.attribute(.inlineCode, at: codeRange.location, effectiveRange: nil) as? Bool == true)
        let font = code.attribute(.font, at: codeRange.location, effectiveRange: nil) as? NSFont
        #expect(font?.pointSize == MessageLayout.inlineCodeFontSize)
    }

    @Test @MainActor func rendersLocalImagesTallerThanAltText() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let imageURL = directory.appendingPathComponent("chart.png")
        let image = NSImage(size: NSSize(width: 80, height: 60), flipped: false) { rect in
            NSColor.systemBlue.setFill()
            rect.fill()
            return true
        }
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else {
            Issue.record("Could not write fixture image")
            return
        }
        try png.write(to: imageURL)
        let markdown = "![Chart](chart.png)"
        let rendered = MessageAttributedText.make(markdown, projectPath: directory.path)
        #expect(rendered.containsAttachments)
        let imageHeight = MessageAttributedText.height(markdown, width: 420, projectPath: directory.path)
        let textHeight = MessageAttributedText.height("Chart", width: 420)
        #expect(imageHeight > textHeight)
    }
}

private extension NSAttributedString {
    var containsAttachments: Bool {
        var found = false
        enumerateAttribute(.attachment, in: NSRange(location: 0, length: length)) { value, _, stop in
            if value != nil {
                found = true
                stop.pointee = true
            }
        }
        return found
    }
}
