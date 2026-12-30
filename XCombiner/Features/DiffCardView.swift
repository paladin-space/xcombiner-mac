import AppKit

final class DiffCardView: NSView {
    var onToggleExpanded: (() -> Void)?

    private let header = NSView()
    private let pathLabel = NSTextField(labelWithString: "")
    private let plusLabel = NSTextField(labelWithString: "")
    private let minusLabel = NSTextField(labelWithString: "")
    private let scrollView = NSScrollView()
    private let linesView = DiffLinesView()
    private let moreButton = NSButton(title: "", target: nil, action: nil)

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    func apply(path: String, card: ChatCard, expanded: Bool) {
        pathLabel.stringValue = path
        let counts = FileDiff.counts(for: card)
        plusLabel.stringValue = "+\(counts.additions)"
        minusLabel.stringValue = "−\(counts.deletions)"
        let lines = FileDiff.displayLines(for: card)
        let visible = FileDiff.visibleLines(lines, expanded: expanded)
        linesView.apply(lines: visible, language: FileDiff.language(for: card))
        let hidden = FileDiff.hiddenChangeCount(lines, expanded: expanded)
        moreButton.isHidden = hidden == 0
        moreButton.title = "Show \(hidden) more changes"
        needsLayout = true
    }

    override func layout() {
        super.layout()
        header.frame = NSRect(x: 0, y: 0, width: bounds.width, height: MessageLayout.diffHeaderHeight)
        plusLabel.sizeToFit()
        minusLabel.sizeToFit()
        let minusWidth = max(28, minusLabel.frame.width)
        let plusWidth = max(28, plusLabel.frame.width)
        minusLabel.frame = NSRect(x: bounds.width - 10 - minusWidth, y: 7, width: minusWidth, height: 18)
        plusLabel.frame = NSRect(x: minusLabel.frame.minX - 8 - plusWidth, y: 7, width: plusWidth, height: 18)
        pathLabel.frame = NSRect(x: 10, y: 7, width: max(40, plusLabel.frame.minX - 18), height: 18)
        let moreHeight = moreButton.isHidden ? 0 : MessageLayout.diffMoreHeight
        let bodyHeight = max(0, bounds.height - MessageLayout.diffHeaderHeight - moreHeight)
        scrollView.frame = NSRect(x: 0, y: MessageLayout.diffHeaderHeight, width: bounds.width, height: bodyHeight)
        let contentWidth = max(bounds.width, linesView.contentWidth)
        linesView.frame = NSRect(x: 0, y: 0, width: contentWidth, height: max(bodyHeight, linesView.contentHeight))
        moreButton.frame = NSRect(x: 10, y: bounds.height - moreHeight, width: bounds.width - 20, height: moreHeight)
    }

    private func configure() {
        wantsLayer = true
        layer?.backgroundColor = NSColor(Theme.codeBlock).cgColor
        layer?.cornerRadius = MessageLayout.diffCornerRadius
        layer?.borderWidth = 1
        layer?.borderColor = NSColor(Theme.stroke).cgColor
        layer?.masksToBounds = true

        pathLabel.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
        pathLabel.textColor = NSColor(Theme.text)
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.isBezeled = false
        pathLabel.drawsBackground = false

        plusLabel.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
        plusLabel.textColor = NSColor(Theme.ok)
        plusLabel.alignment = .right
        plusLabel.isBezeled = false
        plusLabel.drawsBackground = false

        minusLabel.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
        minusLabel.textColor = NSColor(red: 0.937, green: 0.447, blue: 0.447, alpha: 1)
        minusLabel.alignment = .right
        minusLabel.isBezeled = false
        minusLabel.drawsBackground = false

        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.documentView = linesView

        moreButton.isBordered = false
        moreButton.alignment = .left
        moreButton.font = NSFont.systemFont(ofSize: 12)
        moreButton.contentTintColor = NSColor(Theme.muted)
        moreButton.target = self
        moreButton.action = #selector(toggleExpanded)

        addSubview(header)
        header.addSubview(pathLabel)
        header.addSubview(plusLabel)
        header.addSubview(minusLabel)
        addSubview(scrollView)
        addSubview(moreButton)
    }

    @objc private func toggleExpanded() {
        onToggleExpanded?()
    }
}

private final class DiffLinesView: NSView {
    private var lines: [DiffDisplayLine] = []
    private var rendered: [NSAttributedString] = []
    private(set) var contentWidth: CGFloat = 0
    private(set) var contentHeight: CGFloat = 0

    override var isFlipped: Bool { true }

    func apply(lines: [DiffDisplayLine], language: String?) {
        self.lines = lines
        rendered = DiffRendering.attributedLines(lines, language: language)
        let gutter: CGFloat = 72
        let textWidth = rendered.map { ceil($0.size().width) }.max() ?? 0
        contentWidth = gutter + 16 + textWidth
        contentHeight = CGFloat(lines.count) * MessageLayout.diffLineHeight
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        for (index, line) in lines.enumerated() {
            let y = CGFloat(index) * MessageLayout.diffLineHeight
            let row = NSRect(x: 0, y: y, width: bounds.width, height: MessageLayout.diffLineHeight)
            if let background = background(for: line.kind) {
                background.setFill()
                row.fill()
            }
            let oldText = line.oldNumber.map(String.init) ?? ""
            let newText = line.newNumber.map(String.init) ?? ""
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .right
            let numberAttrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor(Theme.muted),
                .paragraphStyle: paragraph,
            ]
            (oldText as NSString).draw(in: NSRect(x: 4, y: y + 1, width: 28, height: 16), withAttributes: numberAttrs)
            (newText as NSString).draw(in: NSRect(x: 34, y: y + 1, width: 28, height: 16), withAttributes: numberAttrs)
            if index < rendered.count {
                rendered[index].draw(at: NSPoint(x: 72, y: y + 1))
            }
        }
    }

    private func background(for kind: DiffDisplayLine.Kind) -> NSColor? {
        switch kind {
        case .add: return NSColor(Theme.diffAdd)
        case .remove: return NSColor(Theme.diffRemove)
        default: return nil
        }
    }
}
