import AppKit
import SwiftUI

struct SlashPaletteList: NSViewRepresentable {
    var items: [SlashPaletteItem]
    var selection: Int
    var query: String
    var onChoose: (SlashPaletteItem) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> StableScrollView {
        context.coordinator.makeScrollView()
    }

    func updateNSView(_ scrollView: StableScrollView, context: Context) {
        context.coordinator.onChoose = onChoose
        context.coordinator.apply(items: items, selection: selection, query: query)
    }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        coordinator.stopObserving()
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var onChoose: (SlashPaletteItem) -> Void = { _ in }

        private let tableView = NSTableView()
        private let scrollView = StableScrollView()
        private var items: [SlashPaletteItem] = []
        private var selection = 0
        private var query = ""
        private var userScrolling = false
        private var observers: [NSObjectProtocol] = []
        private var scrollIdleTask: Task<Void, Never>?

        func stopObserving() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers.removeAll()
            scrollIdleTask?.cancel()
        }

        func makeScrollView() -> StableScrollView {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("palette"))
            column.resizingMask = .autoresizingMask
            tableView.addTableColumn(column)
            tableView.headerView = nil
            tableView.style = .plain
            tableView.backgroundColor = NSColor(Theme.card)
            tableView.selectionHighlightStyle = .none
            tableView.allowsEmptySelection = true
            tableView.intercellSpacing = NSSize(width: 0, height: 2)
            tableView.rowHeight = 46
            tableView.dataSource = self
            tableView.delegate = self
            tableView.target = self
            tableView.action = #selector(chooseClickedRow)
            tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
            scrollView.documentView = tableView
            scrollView.hasVerticalScroller = true
            scrollView.hasHorizontalScroller = false
            scrollView.autohidesScrollers = true
            scrollView.drawsBackground = true
            scrollView.backgroundColor = NSColor(Theme.card)
            scrollView.borderType = .noBorder
            ScrollChrome.stabilize(scrollView)
            scrollView.contentView.postsBoundsChangedNotifications = true
            observeScrolling()
            return scrollView
        }

        func apply(items newItems: [SlashPaletteItem], selection newSelection: Int, query newQuery: String) {
            let previousItems = items
            let previousSelection = selection
            let itemsChanged = newItems != previousItems
            let selectionChanged = newSelection != previousSelection
            let queryChanged = newQuery != query
            guard itemsChanged || selectionChanged || queryChanged else { return }
            items = newItems
            selection = newSelection
            query = newQuery
            let origin = scrollView.contentView.bounds.origin
            if itemsChanged || queryChanged {
                tableView.reloadData()
            } else if selectionChanged {
                refreshSelection(previous: previousSelection)
            }
            if selectionChanged {
                revealSelection()
            } else if !userScrolling {
                ScrollChrome.restoreOrigin(scrollView, origin: origin)
            }
        }

        private func observeScrolling() {
            let center = NotificationCenter.default
            observers.append(center.addObserver(
                forName: NSScrollView.willStartLiveScrollNotification,
                object: scrollView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.userScrolling = true }
            })
            observers.append(center.addObserver(
                forName: NSScrollView.didLiveScrollNotification,
                object: scrollView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.userScrolling = true
                    self?.scheduleScrollIdle()
                }
            })
            observers.append(center.addObserver(
                forName: NSScrollView.didEndLiveScrollNotification,
                object: scrollView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleScrollIdle() }
            })
        }

        private func scheduleScrollIdle() {
            scrollIdleTask?.cancel()
            scrollIdleTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(180))
                guard let self, !Task.isCancelled else { return }
                self.userScrolling = false
            }
        }

        private func refreshSelection(previous: Int) {
            var rows = IndexSet()
            if items.indices.contains(previous) { rows.insert(previous) }
            if items.indices.contains(selection) { rows.insert(selection) }
            guard !rows.isEmpty else { return }
            tableView.reloadData(forRowIndexes: rows, columnIndexes: IndexSet(integer: 0))
        }

        private func revealSelection() {
            guard items.indices.contains(selection) else { return }
            tableView.scrollRowToVisible(selection)
        }

        @objc private func chooseClickedRow() {
            let row = tableView.clickedRow
            guard items.indices.contains(row) else { return }
            onChoose(items[row])
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            items.count
        }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            items[row].height
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            let identifier = NSUserInterfaceItemIdentifier("palette-row")
            let cell = (tableView.makeView(withIdentifier: identifier, owner: nil) as? SlashPaletteCell) ?? SlashPaletteCell()
            cell.identifier = identifier
            cell.configure(item: items[row], selected: row == selection, query: query)
            return cell
        }

        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
            false
        }
    }
}

private final class SlashPaletteCell: NSTableCellView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private let accessoryLabel = NSTextField(labelWithString: "")

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureViews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureViews()
    }

    override func layout() {
        super.layout()
        layoutContents()
    }

    func configure(item: SlashPaletteItem, selected: Bool, query: String) {
        titleLabel.attributedStringValue = highlighted(item.title, query: query, font: titleLabel.font, color: NSColor(Theme.text))
        detailLabel.attributedStringValue = highlighted(item.detail, query: query, font: detailLabel.font, color: NSColor(Theme.muted))
        accessoryLabel.attributedStringValue = highlighted(item.accessory, query: query, font: accessoryLabel.font, color: NSColor(Theme.muted))
        detailLabel.isHidden = item.detail.isEmpty
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.backgroundColor = selected ? NSColor(Theme.accentSoft).cgColor : NSColor.clear.cgColor
        needsLayout = true
    }

    private func highlighted(_ text: String, query: String, font: NSFont?, color: NSColor) -> NSAttributedString {
        let baseFont = font ?? .systemFont(ofSize: 12)
        let result = NSMutableAttributedString(string: text, attributes: [
            .font: baseFont,
            .foregroundColor: color,
        ])
        for range in SlashPalette.highlightRanges(in: text, query: query) {
            result.addAttributes([
                .foregroundColor: NSColor(Theme.accent),
                .font: NSFont.monospacedSystemFont(ofSize: baseFont.pointSize, weight: .semibold),
            ], range: range)
        }
        return result
    }

    private func configureViews() {
        titleLabel.font = .monospacedSystemFont(ofSize: 13, weight: .medium)
        titleLabel.textColor = NSColor(Theme.text)
        titleLabel.lineBreakMode = .byTruncatingTail
        detailLabel.font = .systemFont(ofSize: 12)
        detailLabel.textColor = NSColor(Theme.muted)
        detailLabel.lineBreakMode = .byTruncatingTail
        accessoryLabel.font = .systemFont(ofSize: 11)
        accessoryLabel.textColor = NSColor(Theme.muted)
        accessoryLabel.alignment = .right
        accessoryLabel.lineBreakMode = .byTruncatingTail
        addSubview(titleLabel)
        addSubview(detailLabel)
        addSubview(accessoryLabel)
    }

    private func layoutContents() {
        let accessoryWidth = min(140, max(56, accessoryLabel.intrinsicContentSize.width))
        accessoryLabel.frame = NSRect(x: bounds.width - accessoryWidth - 10, y: 8, width: accessoryWidth, height: 16)
        let textWidth = max(40, accessoryLabel.frame.minX - 18)
        titleLabel.frame = NSRect(x: 10, y: 6, width: textWidth, height: 16)
        detailLabel.frame = NSRect(x: 10, y: 24, width: textWidth, height: 15)
    }
}
