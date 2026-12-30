import AppKit
import SwiftUI

enum SidebarListRow: Equatable, Identifiable {
    case needsHeader(Int)
    case session(SessionSummary, selected: Bool, waiting: Bool)
    case group(name: String, count: Int, open: Bool)
    case emptySearch

    var id: String {
        switch self {
        case .needsHeader: return "needs-header"
        case .session(let session, _, let waiting): return (waiting ? "wait-" : "chat-") + session.sessionId
        case .group(let name, _, _): return "group-" + name
        case .emptySearch: return "empty-search"
        }
    }

    var height: CGFloat {
        switch self {
        case .needsHeader, .group: return 28
        case .session: return 46
        case .emptySearch: return 32
        }
    }
}

enum SidebarListBuilder {
    static func rows(
        needsYou: [SessionSummary],
        groups: [ChatGroup],
        collapsed: Set<String>,
        searchQuery: String,
        selectedSessionId: String?,
        visibleSessionIds: Set<String> = []
    ) -> [SidebarListRow] {
        let selectedIds = visibleSessionIds.isEmpty ? Set(selectedSessionId.map { [$0] } ?? []) : visibleSessionIds
        var rows: [SidebarListRow] = []
        if !needsYou.isEmpty {
            rows.append(.needsHeader(needsYou.count))
            rows.append(contentsOf: needsYou.map {
                .session($0, selected: selectedIds.contains($0.sessionId), waiting: true)
            })
        }
        for group in groups {
            let open = !searchQuery.isEmpty || !collapsed.contains(group.name)
            rows.append(.group(name: group.name, count: group.sessions.count, open: open))
            if open {
                rows.append(contentsOf: group.sessions.map {
                    .session($0, selected: selectedIds.contains($0.sessionId), waiting: false)
                })
            }
        }
        if rows.isEmpty, !searchQuery.isEmpty {
            rows.append(.emptySearch)
        }
        return rows
    }
}

struct SidebarSessionList: NSViewRepresentable {
    var rows: [SidebarListRow]
    var onSelect: (SessionSummary) -> Void
    var onToggleGroup: (String) -> Void
    var onNextWaiting: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> StableScrollView {
        context.coordinator.makeScrollView()
    }

    func updateNSView(_ scrollView: StableScrollView, context: Context) {
        context.coordinator.onSelect = onSelect
        context.coordinator.onToggleGroup = onToggleGroup
        context.coordinator.onNextWaiting = onNextWaiting
        context.coordinator.apply(rows)
    }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        coordinator.stopObserving()
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var onSelect: (SessionSummary) -> Void = { _ in }
        var onToggleGroup: (String) -> Void = { _ in }
        var onNextWaiting: () -> Void = {}

        private let tableView = NSTableView()
        private let scrollView = StableScrollView()
        private var rows: [SidebarListRow] = []
        private var pendingRows: [SidebarListRow]?
        private var observers: [NSObjectProtocol] = []
        private var scrollIdleTask: Task<Void, Never>?
        private var userScrolling = false
        private var applyingUpdate = false
        private var lastClipSize = NSSize.zero
        private var lastStableOrigin = NSPoint.zero

        func stopObserving() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers.removeAll()
            scrollIdleTask?.cancel()
            if userScrolling {
                userScrolling = false
                PaneScroll.sidebar = false
            }
        }

        func makeScrollView() -> StableScrollView {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("chat"))
            column.resizingMask = .autoresizingMask
            tableView.addTableColumn(column)
            tableView.headerView = nil
            tableView.style = .plain
            tableView.backgroundColor = NSColor(Theme.sidebar)
            tableView.selectionHighlightStyle = .none
            tableView.allowsEmptySelection = true
            tableView.intercellSpacing = NSSize(width: 0, height: 2)
            tableView.rowHeight = 46
            tableView.dataSource = self
            tableView.delegate = self
            tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
            scrollView.documentView = tableView
            scrollView.hasVerticalScroller = true
            scrollView.hasHorizontalScroller = false
            scrollView.autohidesScrollers = true
            scrollView.drawsBackground = true
            scrollView.backgroundColor = NSColor(Theme.sidebar)
            scrollView.borderType = .noBorder
            ScrollChrome.stabilize(scrollView)
            scrollView.contentView.postsBoundsChangedNotifications = true
            observeScrolling()
            return scrollView
        }

        func apply(_ newRows: [SidebarListRow]) {
            if userScrolling {
                pendingRows = newRows
                return
            }
            commit(newRows)
        }

        private func commit(_ newRows: [SidebarListRow]) {
            guard newRows != rows else {
                pendingRows = nil
                return
            }
            let previous = rows
            rows = newRows
            pendingRows = nil
            applyingUpdate = true
            if previous.map(\.id) == newRows.map(\.id) {
                let changed = IndexSet(newRows.indices.filter { previous[$0] != newRows[$0] })
                if !changed.isEmpty {
                    tableView.reloadData(forRowIndexes: changed, columnIndexes: IndexSet(integer: 0))
                }
            } else {
                tableView.reloadData()
            }
            applyingUpdate = false
        }

        private func observeScrolling() {
            let center = NotificationCenter.default
            observers.append(center.addObserver(
                forName: NSScrollView.willStartLiveScrollNotification,
                object: scrollView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.beginUserScroll()
                }
            })
            observers.append(center.addObserver(
                forName: NSScrollView.didLiveScrollNotification,
                object: scrollView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.beginUserScroll()
                    self?.scheduleScrollIdle()
                }
            })
            observers.append(center.addObserver(
                forName: NSScrollView.didEndLiveScrollNotification,
                object: scrollView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.scheduleScrollIdle()
                }
            })
            observers.append(center.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleBoundsChange()
                }
            })
        }

        private func handleBoundsChange() {
            guard !applyingUpdate else { return }
            if lastClipSize == .zero {
                lastClipSize = scrollView.contentView.bounds.size
                lastStableOrigin = scrollView.contentView.bounds.origin
                return
            }
            if ScrollChrome.clipSizeChanged(scrollView, previous: lastClipSize) {
                lastClipSize = scrollView.contentView.bounds.size
                if userScrolling {
                    lastStableOrigin = scrollView.contentView.bounds.origin
                    return
                }
                applyingUpdate = true
                ScrollChrome.restoreOrigin(scrollView, origin: lastStableOrigin)
                applyingUpdate = false
                return
            }
            lastClipSize = scrollView.contentView.bounds.size
            lastStableOrigin = scrollView.contentView.bounds.origin
            beginUserScroll()
            scheduleScrollIdle()
        }

        private func beginUserScroll() {
            userScrolling = true
            PaneScroll.sidebar = true
        }

        private func scheduleScrollIdle() {
            scrollIdleTask?.cancel()
            scrollIdleTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(180))
                guard let self, !Task.isCancelled else { return }
                self.finishUserScroll()
            }
        }

        private func finishUserScroll() {
            userScrolling = false
            PaneScroll.sidebar = false
            if let pendingRows {
                commit(pendingRows)
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            rows.count
        }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            rows[row].height
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            let item = rows[row]
            let identifier = NSUserInterfaceItemIdentifier(cellIdentifier(item))
            let cell = (tableView.makeView(withIdentifier: identifier, owner: nil) as? SidebarListCell) ?? SidebarListCell()
            cell.identifier = identifier
            cell.configure(
                row: item,
                onSelect: onSelect,
                onToggleGroup: onToggleGroup,
                onNextWaiting: onNextWaiting
            )
            return cell
        }

        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
            false
        }

        private func cellIdentifier(_ row: SidebarListRow) -> String {
            switch row {
            case .needsHeader: return "needs"
            case .session: return "session"
            case .group: return "group"
            case .emptySearch: return "empty"
            }
        }
    }
}

private final class SidebarListCell: NSTableCellView {
    private let button = NSButton(title: "", target: nil, action: nil)
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let timeLabel = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")
    private let statusDot = NSView()
    private let terminalIcon = NSImageView()
    private var row: SidebarListRow?
    private var onSelect: ((SessionSummary) -> Void)?
    private var onToggleGroup: ((String) -> Void)?
    private var onNextWaiting: (() -> Void)?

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

    func configure(
        row: SidebarListRow,
        onSelect: @escaping (SessionSummary) -> Void,
        onToggleGroup: @escaping (String) -> Void,
        onNextWaiting: @escaping () -> Void
    ) {
        self.row = row
        self.onSelect = onSelect
        self.onToggleGroup = onToggleGroup
        self.onNextWaiting = onNextWaiting
        apply(row)
        needsLayout = true
    }

    @objc private func clicked() {
        guard let row else { return }
        switch row {
        case .session(let session, _, _):
            onSelect?(session)
        case .group(let name, _, _):
            onToggleGroup?(name)
        case .needsHeader:
            onNextWaiting?()
        case .emptySearch:
            break
        }
    }

    private func configureViews() {
        wantsLayer = true
        button.isBordered = false
        button.title = ""
        button.target = self
        button.action = #selector(clicked)
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        titleLabel.textColor = NSColor(Theme.text)
        titleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.font = NSFont.systemFont(ofSize: 12)
        subtitleLabel.lineBreakMode = .byTruncatingTail
        timeLabel.font = NSFont.systemFont(ofSize: 12)
        timeLabel.textColor = NSColor(Theme.muted)
        timeLabel.alignment = .right
        countLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        countLabel.textColor = NSColor(Theme.muted)
        countLabel.alignment = .right
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 4
        terminalIcon.image = NSImage(systemSymbolName: "terminal", accessibilityDescription: nil)
        terminalIcon.contentTintColor = NSColor(Theme.muted)
        addSubview(statusDot)
        addSubview(titleLabel)
        addSubview(subtitleLabel)
        addSubview(timeLabel)
        addSubview(countLabel)
        addSubview(terminalIcon)
        addSubview(button)
    }

    private func apply(_ row: SidebarListRow) {
        hideAll()
        button.isHidden = false
        switch row {
        case .needsHeader(let count):
            titleLabel.isHidden = false
            titleLabel.stringValue = "Needs you · \(count)"
            titleLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
            titleLabel.textColor = NSColor(Theme.wait)
            countLabel.isHidden = false
            countLabel.stringValue = "Next ⌘J"
            countLabel.textColor = NSColor(Theme.wait)
            layer?.backgroundColor = NSColor(Theme.waitBackground).cgColor
            layer?.cornerRadius = 8
        case .group(let name, let count, let open):
            titleLabel.isHidden = false
            titleLabel.stringValue = (open ? "▾  " : "▸  ") + name
            titleLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
            titleLabel.textColor = NSColor(Theme.muted)
            countLabel.isHidden = false
            countLabel.stringValue = "\(count)"
            countLabel.textColor = NSColor(Theme.muted)
            layer?.backgroundColor = NSColor.clear.cgColor
        case .session(let session, let selected, _):
            statusDot.isHidden = false
            statusDot.layer?.backgroundColor = NSColor(statusColor(session.status)).cgColor
            titleLabel.isHidden = false
            titleLabel.stringValue = session.title
            titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
            titleLabel.textColor = NSColor(Theme.text)
            subtitleLabel.isHidden = false
            subtitleLabel.stringValue = subtitle(session)
            subtitleLabel.textColor = NSColor(session.status == .waiting ? Theme.wait : Theme.muted)
            timeLabel.isHidden = false
            timeLabel.stringValue = RelativeTime.string(from: session.lastModified)
            terminalIcon.isHidden = !session.isExternal
            layer?.backgroundColor = selected ? NSColor(Theme.accentSoft).cgColor : NSColor.clear.cgColor
            layer?.cornerRadius = 7
        case .emptySearch:
            titleLabel.isHidden = false
            titleLabel.stringValue = "No chats match your search."
            titleLabel.font = NSFont.systemFont(ofSize: 12.5)
            titleLabel.textColor = NSColor(Theme.muted)
            button.isHidden = true
            layer?.backgroundColor = NSColor.clear.cgColor
        }
    }

    private func hideAll() {
        statusDot.isHidden = true
        titleLabel.isHidden = true
        subtitleLabel.isHidden = true
        timeLabel.isHidden = true
        countLabel.isHidden = true
        terminalIcon.isHidden = true
    }

    private func layoutContents() {
        button.frame = bounds
        guard let row else { return }
        switch row {
        case .needsHeader, .group, .emptySearch:
            titleLabel.frame = NSRect(x: 9, y: 5, width: max(40, bounds.width - 90), height: 18)
            countLabel.frame = NSRect(x: bounds.width - 78, y: 5, width: 70, height: 18)
        case .session:
            statusDot.frame = NSRect(x: 9, y: 10, width: 8, height: 8)
            titleLabel.frame = NSRect(x: 26, y: 4, width: max(40, bounds.width - 36), height: 18)
            let timeWidth: CGFloat = 28
            timeLabel.frame = NSRect(x: bounds.width - timeWidth - 8, y: 24, width: timeWidth, height: 16)
            let iconWidth: CGFloat = terminalIcon.isHidden ? 0 : 16
            terminalIcon.frame = NSRect(x: bounds.width - timeWidth - iconWidth - 10, y: 24, width: 14, height: 14)
            subtitleLabel.frame = NSRect(x: 26, y: 24, width: max(40, bounds.width - 44 - timeWidth - iconWidth), height: 16)
        }
    }

    private func subtitle(_ session: SessionSummary) -> String {
        if session.status == .waiting {
            let project = URL(fileURLWithPath: session.cwd).lastPathComponent
            return [project, session.waitingFor].compactMap { $0 }.joined(separator: " · ")
        }
        return session.gitBranch ?? session.status.rawValue
    }

    private func statusColor(_ status: SessionStatus) -> Color {
        switch status {
        case .waiting: return Theme.wait
        case .working: return Theme.ok
        case .idle, .done: return Theme.muted
        }
    }
}
