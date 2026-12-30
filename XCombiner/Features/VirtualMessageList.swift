import AppKit
import SwiftUI

struct VirtualMessageList: NSViewRepresentable {
    var messages: [ChatMessage]
    var liveText: String
    var canLoadEarlier: Bool
    var sessionKey: String
    var isWorking: Bool
    var turnStartedAt: Date?
    var style: TranscriptStyle
    var projectPath: String
    var expandedGroups: Set<String>
    var expandedCalls: Set<String>
    var expandedPastes: Set<String>
    var onLoadEarlier: () -> Void
    var onToggleGroup: (String) -> Void
    var onToggleCall: (String) -> Void
    var onTogglePaste: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        context.coordinator.makeScrollView()
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.onLoadEarlier = onLoadEarlier
        context.coordinator.onToggleGroup = onToggleGroup
        context.coordinator.onToggleCall = onToggleCall
        context.coordinator.onTogglePaste = onTogglePaste
        context.coordinator.projectPath = projectPath
        let signature = TranscriptSignature(
            messages: messages,
            liveText: liveText,
            canLoadEarlier: canLoadEarlier,
            sessionKey: sessionKey,
            isWorking: isWorking,
            turnStartedAt: turnStartedAt,
            style: style,
            projectPath: projectPath,
            expandedGroups: expandedGroups,
            expandedCalls: expandedCalls,
            expandedPastes: expandedPastes
        )
        guard context.coordinator.shouldRebuild(signature) else { return }
        context.coordinator.scheduleApply(
            rows: TranscriptGrouping.build(
                messages: messages,
                liveText: liveText,
                canLoadEarlier: canLoadEarlier,
                isWorking: isWorking,
                turnStartedAt: turnStartedAt,
                style: style,
                projectPath: projectPath,
                expandedGroups: expandedGroups,
                expandedCalls: expandedCalls,
                expandedPastes: expandedPastes
            ),
            sessionKey: sessionKey
        )
    }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        coordinator.stopObserving()
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var onLoadEarlier: () -> Void = {}
        var onToggleGroup: (String) -> Void = { _ in }
        var onToggleCall: (String) -> Void = { _ in }
        var onTogglePaste: (String) -> Void = { _ in }
        var projectPath = ""

        private let tableView = TranscriptTableView()
        private let scrollView = StableScrollView()
        private var rows: [TranscriptItem] = []
        private var heights: [String: CachedHeight] = [:]
        private var fallbackHeights: [String: CGFloat] = [:]
        private var sessionKey = ""
        private var followMode: TranscriptFollowMode = .followingBottom
        private var applyingUpdate = false
        private var userScrolling = false
        private var measuredWidth: CGFloat = 0
        private var pendingRows: [TranscriptItem]?
        private var pendingSessionKey: String?
        private var applyScheduled = false
        private var observers: [NSObjectProtocol] = []
        private var elapsedTimer: Timer?
        private var measureTask: Task<Void, Never>?
        private var resizeSettleTask: Task<Void, Never>?
        private var scrollIdleTask: Task<Void, Never>?
        private var hadLiveRow = false
        private var widthGeneration = 0
        private var staleOffscreenHeights = false
        private var liveResizing = false
        private var appliedSignature: TranscriptSignature?
        private var pendingHeightIndexes = IndexSet()
        private var expandedDiffs: Set<String> = []
        private var deferredMeasurementPending = false
        private var lastClipSize = NSSize.zero
        private var lastStableOrigin = NSPoint.zero

        fileprivate func shouldRebuild(_ signature: TranscriptSignature) -> Bool {
            guard appliedSignature != signature else { return false }
            appliedSignature = signature
            return true
        }

        func stopObserving() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers.removeAll()
            elapsedTimer?.invalidate()
            elapsedTimer = nil
            resizeSettleTask?.cancel()
            measureTask?.cancel()
            scrollIdleTask?.cancel()
            if userScrolling {
                userScrolling = false
                PaneScroll.chat = false
            }
        }

        func makeScrollView() -> StableScrollView {
            configureTable()
            scrollView.documentView = tableView
            scrollView.hasVerticalScroller = true
            scrollView.hasHorizontalScroller = false
            scrollView.autohidesScrollers = true
            scrollView.drawsBackground = true
            scrollView.backgroundColor = NSColor(Theme.window)
            scrollView.borderType = .noBorder
            ScrollChrome.stabilize(scrollView)
            scrollView.contentView.postsBoundsChangedNotifications = true
            observeScrolling()
            tableView.onWidthChange = { [weak self] in
                self?.handleWidthChange()
            }
            return scrollView
        }

        func scheduleApply(rows: [TranscriptItem], sessionKey: String) {
            pendingRows = rows
            pendingSessionKey = sessionKey
            guard !applyScheduled else { return }
            applyScheduled = true
            DispatchQueue.main.async { [weak self] in
                self?.flushPendingApply()
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            rows.count
        }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            height(for: rows[row], index: row)
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            let cell = recycledCell(in: tableView)
            configure(cell, row: row)
            return cell
        }

        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
            false
        }

        private func flushPendingApply() {
            applyScheduled = false
            guard let pendingRows, let pendingSessionKey else { return }
            if pendingSessionKey == sessionKey, pendingRows == rows { return }
            apply(rows: pendingRows, sessionKey: pendingSessionKey)
        }

        private func apply(rows newRows: [TranscriptItem], sessionKey newSessionKey: String) {
            let sessionChanged = newSessionKey != sessionKey
            let previousRows = rows
            sessionKey = newSessionKey
            let plan = sessionChanged ? .reset : TranscriptDiff.plan(from: previousRows, to: newRows)
            if plan == .none {
                rows = newRows
                syncElapsedTimer()
                return
            }
            let anchor = followMode == .readingHistory ? captureAnchor() : nil
            applyingUpdate = true
            rows = newRows
            syncElapsedTimer()
            apply(plan, previousRows: previousRows)
            restoreViewport(anchor: anchor)
            applyingUpdate = false
            scheduleDeferredMeasurement()
            applyPendingHeightChangesIfIdle()
            hadLiveRow = newRows.contains(where: isLive)
            if sessionChanged {
                expandedDiffs.removeAll()
                followMode = .followingBottom
                scrollToBottomIfNeeded()
            }
        }

        private func apply(_ plan: TranscriptPlan, previousRows: [TranscriptItem]) {
            switch plan {
            case .none:
                break
            case .update(let indexes):
                updateRows(indexes)
            case .splice(let prefix, let removeCount, let insertCount):
                tableView.beginUpdates()
                if removeCount > 0 {
                    tableView.removeRows(at: IndexSet(integersIn: prefix..<(prefix + removeCount)), withAnimation: [])
                }
                if insertCount > 0 {
                    tableView.insertRows(at: IndexSet(integersIn: prefix..<(prefix + insertCount)), withAnimation: [])
                }
                tableView.endUpdates()
                updateRows(changedSurvivingIndexes(from: previousRows, to: rows))
            case .reset:
                tableView.reloadData()
                tableView.layoutSubtreeIfNeeded()
            }
        }

        private func configureTable() {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("message"))
            column.resizingMask = .autoresizingMask
            tableView.addTableColumn(column)
            tableView.headerView = nil
            tableView.style = .plain
            tableView.backgroundColor = NSColor(Theme.window)
            tableView.selectionHighlightStyle = .none
            tableView.allowsColumnResizing = false
            tableView.allowsEmptySelection = true
            tableView.intercellSpacing = .zero
            tableView.usesAutomaticRowHeights = false
            tableView.rowHeight = 72
            tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
            tableView.dataSource = self
            tableView.delegate = self
            tableView.sizeLastColumnToFit()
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
                    self?.handleUserScroll()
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
            observers.append(center.addObserver(
                forName: .markdownImageDidLoad,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.reloadAfterImageLoad()
                }
            })
        }

        private func reloadAfterImageLoad() {
            heights.removeAll(keepingCapacity: true)
            fallbackHeights.removeAll(keepingCapacity: true)
            tableView.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<rows.count))
            refreshVisibleCells()
        }

        private func recycledCell(in tableView: NSTableView) -> MessageTableCell {
            let identifier = NSUserInterfaceItemIdentifier("MessageCell")
            if let cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? MessageTableCell {
                return cell
            }
            let cell = MessageTableCell()
            cell.identifier = identifier
            return cell
        }

        private func changedSurvivingIndexes(from previousRows: [TranscriptItem], to newRows: [TranscriptItem]) -> [Int] {
            let previous = Dictionary(uniqueKeysWithValues: previousRows.map { ($0.id, $0) })
            return newRows.indices.filter { index in
                guard let old = previous[newRows[index].id] else { return false }
                return old != newRows[index]
            }
        }

        private func updateRows(_ indexes: [Int]) {
            let changed = IndexSet(indexes.filter { rows.indices.contains($0) })
            guard !changed.isEmpty else { return }
            var heightChanges = IndexSet()
            for index in changed {
                let row = rows[index]
                let previous = heights[row.id]?.height
                let next = height(for: row, index: index)
                if previous == nil || abs((previous ?? next) - next) > 0.5 {
                    heightChanges.insert(index)
                }
                refreshVisibleCell(at: index)
            }
            guard !heightChanges.isEmpty else { return }
            if isScrollActive {
                pendingHeightIndexes.formUnion(heightChanges)
                return
            }
            noteHeightChanges(heightChanges)
        }

        private func refreshVisibleCell(at index: Int) {
            guard let cell = tableView.view(atColumn: 0, row: index, makeIfNecessary: false) as? MessageTableCell else { return }
            configure(cell, row: index)
        }

        private func configure(_ cell: MessageTableCell, row: Int) {
            let animateEnd = hadLiveRow && !rows.contains(where: isLive) && shouldAnimate()
            cell.configure(
                row: rows[row],
                previous: row > 0 ? rows[row - 1] : nil,
                width: columnWidth(),
                projectPath: projectPath,
                diffExpanded: expandedDiffs.contains(rows[row].id),
                toolExpanded: isToolExpanded(at: row),
                animateAppearance: animateEnd && row == rows.count - 1,
                onLoadEarlier: onLoadEarlier,
                onToggleGroup: onToggleGroup,
                onToggleCall: onToggleCall,
                onTogglePaste: onTogglePaste,
                onToggleDiff: { [weak self] id in
                    self?.toggleDiff(id)
                }
            )
        }

        private func isToolExpanded(at index: Int) -> Bool {
            guard index + 1 < rows.count else { return false }
            switch rows[index] {
            case .toolGroup:
                if case .toolCall = rows[index + 1] { return true }
                return false
            case .toolCall(let id, _, _, _):
                if case .toolDetail(let detailId, _) = rows[index + 1] {
                    return detailId == id + "-detail"
                }
                return false
            default:
                return false
            }
        }

        private func toggleDiff(_ id: String) {
            if expandedDiffs.contains(id) {
                expandedDiffs.remove(id)
            } else {
                expandedDiffs.insert(id)
            }
            heights[id] = nil
            fallbackHeights[id] = nil
            if let index = rows.firstIndex(where: { $0.id == id }) {
                tableView.noteHeightOfRows(withIndexesChanged: IndexSet(integer: index))
                refreshVisibleCell(at: index)
            }
        }

        private func restoreViewport(anchor: ViewportAnchor?) {
            if followMode == .followingBottom {
                scrollToBottomIfNeeded()
                return
            }
            if let anchor {
                restoreAnchor(anchor)
            }
        }

        private func captureAnchor() -> ViewportAnchor? {
            let visible = tableView.rows(in: tableView.visibleRect)
            guard visible.length > 0, visible.location < rows.count else { return nil }
            let rowRect = tableView.rect(ofRow: visible.location)
            return ViewportAnchor(
                id: rows[visible.location].id,
                offsetFromRowTop: tableView.visibleRect.minY - rowRect.minY
            )
        }

        private func restoreAnchor(_ anchor: ViewportAnchor) {
            guard let index = rows.firstIndex(where: { $0.id == anchor.id }) else { return }
            let rowRect = tableView.rect(ofRow: index)
            let clip = scrollView.contentView
            var proposed = clip.bounds
            proposed.origin.y = rowRect.minY + anchor.offsetFromRowTop
            let constrained = clip.constrainBoundsRect(proposed)
            clip.scroll(to: constrained.origin)
            scrollView.reflectScrolledClipView(clip)
        }

        private func scrollToBottomIfNeeded() {
            guard followMode == .followingBottom, !userScrolling, !rows.isEmpty else { return }
            tableView.layoutSubtreeIfNeeded()
            let clip = scrollView.contentView
            let maxY = max(0, tableView.frame.height - clip.bounds.height)
            guard abs(clip.bounds.origin.y - maxY) > 1 else { return }
            let wasApplying = applyingUpdate
            applyingUpdate = true
            clip.scroll(to: NSPoint(x: 0, y: maxY))
            scrollView.reflectScrolledClipView(clip)
            applyingUpdate = wasApplying
        }

        private var isScrollActive: Bool {
            userScrolling || PaneScroll.any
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
                if followMode == .followingBottom {
                    scrollToBottomIfNeeded()
                } else {
                    ScrollChrome.restoreOrigin(scrollView, origin: lastStableOrigin)
                }
                applyingUpdate = false
                return
            }
            lastClipSize = scrollView.contentView.bounds.size
            lastStableOrigin = scrollView.contentView.bounds.origin
            beginUserScroll()
            handleUserScroll()
            scheduleScrollIdle()
        }

        private func beginUserScroll() {
            userScrolling = true
            PaneScroll.chat = true
            measureTask?.cancel()
            measureTask = nil
            deferredMeasurementPending = true
        }

        private func handleUserScroll() {
            guard !applyingUpdate else { return }
            beginUserScroll()
            followMode = TranscriptFollowPolicy.mode(
                current: followMode,
                distanceFromBottom: distanceFromBottom(),
                userScrolling: true
            )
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
            PaneScroll.chat = false
            followMode = TranscriptFollowPolicy.mode(
                current: followMode,
                distanceFromBottom: distanceFromBottom(),
                userScrolling: true
            )
            applyPendingHeightChangesIfIdle()
            if deferredMeasurementPending {
                scheduleDeferredMeasurement()
            }
        }

        private func applyPendingHeightChangesIfIdle() {
            guard !isScrollActive, !pendingHeightIndexes.isEmpty else { return }
            let indexes = pendingHeightIndexes
            pendingHeightIndexes = []
            noteHeightChanges(indexes)
        }

        private func noteHeightChanges(_ indexes: IndexSet) {
            guard !indexes.isEmpty else { return }
            let anchor = followMode == .readingHistory ? captureAnchor() : nil
            applyingUpdate = true
            NSAnimationContext.beginGrouping()
            NSAnimationContext.current.duration = 0
            NSAnimationContext.current.allowsImplicitAnimation = false
            tableView.noteHeightOfRows(withIndexesChanged: indexes)
            NSAnimationContext.endGrouping()
            restoreViewport(anchor: anchor)
            applyingUpdate = false
        }

        private func handleWidthChange() {
            let width = columnWidth()
            guard width > 1, abs(width - measuredWidth) > 0.5 else { return }
            let hadWidth = measuredWidth > 1
            measuredWidth = width
            widthGeneration += 1
            staleOffscreenHeights = true
            if hadWidth {
                liveResizing = true
                measureTask?.cancel()
                refreshVisibleCells()
                scheduleWidthSettle(generation: widthGeneration)
                return
            }
            liveResizing = false
            heights.removeAll(keepingCapacity: true)
            let anchor = followMode == .readingHistory ? captureAnchor() : nil
            applyingUpdate = true
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                context.allowsImplicitAnimation = false
                tableView.noteHeightOfRows(withIndexesChanged: visibleRowIndexes(overscan: 4))
            }
            refreshVisibleCells()
            restoreViewport(anchor: anchor)
            applyingUpdate = false
            scheduleDeferredMeasurement()
        }

        private func scheduleWidthSettle(generation: Int) {
            resizeSettleTask?.cancel()
            resizeSettleTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(80))
                guard let self, self.widthGeneration == generation else { return }
                self.liveResizing = false
                self.staleOffscreenHeights = false
                self.heights.removeAll(keepingCapacity: true)
                let visible = self.visibleRowIndexes(overscan: 6)
                let anchor = self.followMode == .readingHistory ? self.captureAnchor() : nil
                self.applyingUpdate = true
                NSAnimationContext.beginGrouping()
                NSAnimationContext.current.duration = 0
                NSAnimationContext.current.allowsImplicitAnimation = false
                self.tableView.noteHeightOfRows(withIndexesChanged: visible)
                NSAnimationContext.endGrouping()
                self.refreshVisibleCells()
                self.restoreViewport(anchor: anchor)
                self.applyingUpdate = false
                self.scheduleDeferredMeasurement()
            }
        }

        private func refreshVisibleCells() {
            let visible = visibleRowIndexes(overscan: 0)
            for index in visible {
                refreshVisibleCell(at: index)
            }
        }

        private func visibleRowIndexes(overscan: Int) -> IndexSet {
            let visible = tableView.rows(in: tableView.visibleRect)
            guard visible.length > 0 else { return [] }
            let start = max(0, visible.location - overscan)
            let end = min(rows.count, visible.location + visible.length + overscan)
            return IndexSet(integersIn: start..<end)
        }

        private func height(for row: TranscriptItem, index: Int) -> CGFloat {
            let width = max(columnWidth(), 1)
            let previous = index > 0 ? rows[index - 1] : nil
            if let cached = heights[row.id], cached.matches(row: row, width: width, previousId: previous?.id, diffExpanded: expandedDiffs.contains(row.id)) {
                return cached.height
            }
            if liveResizing || isScrollActive {
                if let fallback = fallbackHeights[row.id] { return fallback }
                if let cached = heights[row.id] { return cached.height }
                return estimatedHeight(for: row)
            }
            let visible = tableView.rows(in: tableView.visibleRect)
            let nearVisible = visible.length == 0 ? index < 24 : visibleRowIndexes(overscan: 8).contains(index)
            if !nearVisible {
                if let fallback = fallbackHeights[row.id] { return fallback }
                return estimatedHeight(for: row)
            }
            return measure(row, index: index, width: width)
        }

        private func measure(_ row: TranscriptItem, index: Int, width: CGFloat) -> CGFloat {
            let previous = index > 0 ? rows[index - 1] : nil
            let measured = MessageMetrics.height(
                for: row,
                width: width,
                projectPath: projectPath,
                previous: previous,
                diffExpanded: expandedDiffs.contains(row.id)
            )
            heights[row.id] = CachedHeight(row: row, width: width, height: measured, previousId: previous?.id, diffExpanded: expandedDiffs.contains(row.id))
            fallbackHeights[row.id] = measured
            return measured
        }

        private func estimatedHeight(for row: TranscriptItem) -> CGFloat {
            switch row {
            case .loadEarlier: return 32
            case .toolGroup, .toolCall, .edit, .live, .paste: return 44
            case .user(_, let text), .assistantText(_, let text, _), .notice(_, let text, _), .failure(_, let text, _):
                return min(420, 56 + CGFloat(text.count / 80) * 18)
            case .toolDetail, .editDiff: return 120
            }
        }

        private func scheduleDeferredMeasurement() {
            measureTask?.cancel()
            deferredMeasurementPending = true
            measureTask = Task { @MainActor [weak self] in
                guard let self else { return }
                var index = 0
                while index < self.rows.count {
                    if Task.isCancelled { return }
                    if self.liveResizing || self.isScrollActive {
                        self.deferredMeasurementPending = true
                        return
                    }
                    let end = min(self.rows.count, index + 6)
                    var changed = IndexSet()
                    let width = max(self.columnWidth(), 1)
                    for rowIndex in index..<end {
                        let row = self.rows[rowIndex]
                        let previousRow = rowIndex > 0 ? self.rows[rowIndex - 1] : nil
                        if let cached = self.heights[row.id], cached.matches(row: row, width: width, previousId: previousRow?.id, diffExpanded: self.expandedDiffs.contains(row.id)) { continue }
                        let previous = self.fallbackHeights[row.id] ?? self.estimatedHeight(for: row)
                        let measured = self.measure(row, index: rowIndex, width: width)
                        if abs(previous - measured) > 0.5 {
                            changed.insert(rowIndex)
                        }
                    }
                    if !changed.isEmpty {
                        if self.liveResizing || self.isScrollActive {
                            self.pendingHeightIndexes.formUnion(changed)
                            self.deferredMeasurementPending = true
                            return
                        }
                        self.noteHeightChanges(changed)
                    }
                    index = end
                    await Task.yield()
                }
                self.deferredMeasurementPending = false
            }
        }

        private func columnWidth() -> CGFloat {
            let clipWidth = scrollView.contentView.bounds.width
            let tableWidth = tableView.bounds.width
            let column = tableView.tableColumns.first?.width ?? 0
            return [clipWidth, tableWidth, column].filter { $0 > 1 }.min() ?? max(tableWidth, 1)
        }

        private func distanceFromBottom() -> CGFloat {
            let visible = scrollView.contentView.documentVisibleRect
            return TranscriptFollowPolicy.distanceFromBottom(
                visibleMaxY: visible.maxY,
                documentHeight: tableView.bounds.height
            )
        }

        private func isLive(_ row: TranscriptItem) -> Bool {
            if case .live = row { return true }
            return false
        }

        private func shouldAnimate() -> Bool {
            guard tableView.window?.isVisible == true, tableView.visibleRect.height > 0 else { return false }
            return !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        }

        private func syncElapsedTimer() {
            let needsTimer = rows.contains(where: isLive)
            if needsTimer, elapsedTimer == nil {
                elapsedTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.refreshLiveRow()
                    }
                }
            } else if !needsTimer {
                elapsedTimer?.invalidate()
                elapsedTimer = nil
            }
        }

        private func refreshLiveRow() {
            guard let index = rows.firstIndex(where: isLive) else { return }
            guard tableView.window?.isVisible == true else { return }
            guard let cell = tableView.view(atColumn: 0, row: index, makeIfNecessary: false) as? MessageTableCell else { return }
            cell.refreshLiveElapsed()
        }
    }
}

private struct TranscriptSignature: Equatable {
    let messages: [ChatMessage]
    let liveText: String
    let canLoadEarlier: Bool
    let sessionKey: String
    let isWorking: Bool
    let turnStartedAt: Date?
    let style: TranscriptStyle
    let projectPath: String
    let expandedGroups: Set<String>
    let expandedCalls: Set<String>
    let expandedPastes: Set<String>
}

private struct CachedHeight {
    let row: TranscriptItem
    let width: CGFloat
    let height: CGFloat
    let previousId: String?
    let diffExpanded: Bool

    func matches(row: TranscriptItem, width: CGFloat, previousId: String?, diffExpanded: Bool) -> Bool {
        self.row == row && abs(self.width - width) < 0.5 && self.previousId == previousId && self.diffExpanded == diffExpanded
    }
}

private struct ViewportAnchor {
    let id: String
    let offsetFromRowTop: CGFloat
}

private final class TranscriptTableView: NSTableView {
    var onWidthChange: (() -> Void)?
    private var lastWidth: CGFloat = 0

    override func layout() {
        super.layout()
        guard abs(bounds.width - lastWidth) > 0.5 else { return }
        lastWidth = bounds.width
        onWidthChange?()
    }
}

final class MessageTableCell: NSTableCellView {
    private let loadEarlierButton = NSButton(title: "Load earlier", target: nil, action: nil)
    private let bubble = NSView()
    private let avatar = AvatarBadgeView()
    private let nameLabel = NSTextField(labelWithString: "Claude")
    private let timeLabel = NSTextField(labelWithString: "")
    private let textView = NSTextView()
    private let actionButton = NSButton(title: "", target: nil, action: nil)
    private let metaLabel = NSTextField(labelWithString: "")
    private let liveDot = NSView()
    private let toolIcon = NSImageView()
    private let toolChevron = NSImageView()
    private let toolHover = NSView()
    private let diffCard = DiffCardView()
    private var onLoadEarlier: (() -> Void)?
    private var onToggleGroup: ((String) -> Void)?
    private var onToggleCall: ((String) -> Void)?
    private var onTogglePaste: ((String) -> Void)?
    private var onToggleDiff: ((String) -> Void)?
    private var currentRow: TranscriptItem?
    private var previousRow: TranscriptItem?
    private var projectPath = ""
    private var currentWidth: CGFloat = 0
    private var sourceText = ""
    private var diffExpanded = false
    private var toolExpanded = false
    private var hovering = false
    private var shimmer: CAGradientLayer?
    private var tracking: NSTrackingArea?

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

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if isToolRowHit(point) {
            actionClicked()
            return
        }
        super.mouseDown(with: event)
    }

    func configure(
        row: TranscriptItem,
        previous: TranscriptItem? = nil,
        width: CGFloat,
        projectPath: String = "",
        diffExpanded: Bool = false,
        toolExpanded: Bool = false,
        animateAppearance: Bool,
        onLoadEarlier: @escaping () -> Void,
        onToggleGroup: @escaping (String) -> Void,
        onToggleCall: @escaping (String) -> Void,
        onTogglePaste: @escaping (String) -> Void,
        onToggleDiff: @escaping (String) -> Void = { _ in }
    ) {
        self.onLoadEarlier = onLoadEarlier
        self.onToggleGroup = onToggleGroup
        self.onToggleCall = onToggleCall
        self.onTogglePaste = onTogglePaste
        self.onToggleDiff = onToggleDiff
        currentRow = row
        previousRow = previous
        currentWidth = width
        self.projectPath = projectPath
        self.diffExpanded = diffExpanded
        self.toolExpanded = toolExpanded
        apply(row)
        needsLayout = true
        alphaValue = 1
        if animateAppearance {
            alphaValue = 0
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                animator().alphaValue = 1
            }
        }
    }

    @objc private func loadEarlierClicked() {
        onLoadEarlier?()
    }

    @objc private func actionClicked() {
        guard let currentRow else { return }
        switch currentRow {
        case .toolGroup(let id, _, _, _):
            onToggleGroup?(id)
        case .toolCall(let id, _, _, _):
            onToggleCall?(id)
        case .paste(let id, _, _):
            onTogglePaste?(id)
        default:
            break
        }
    }

    private func configureViews() {
        wantsLayer = true
        loadEarlierButton.isBordered = false
        loadEarlierButton.font = NSFont.systemFont(ofSize: 13)
        loadEarlierButton.contentTintColor = NSColor(Theme.muted)
        loadEarlierButton.target = self
        loadEarlierButton.action = #selector(loadEarlierClicked)
        loadEarlierButton.alignment = .left

        bubble.wantsLayer = true
        bubble.layer?.backgroundColor = NSColor(Theme.accentSoft).cgColor
        bubble.layer?.cornerRadius = 14

        nameLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        nameLabel.textColor = NSColor(Theme.claude)
        nameLabel.isBezeled = false
        nameLabel.drawsBackground = false

        timeLabel.font = NSFont.systemFont(ofSize: 12)
        timeLabel.textColor = NSColor(Theme.muted)
        timeLabel.isBezeled = false
        timeLabel.drawsBackground = false

        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.replaceLayoutManager(InlineCodeLayoutManager())
        textView.isVerticallyResizable = false
        textView.isHorizontallyResizable = false
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.heightTracksTextView = false
        textView.textContainer?.lineBreakMode = .byWordWrapping
        textView.clipsToBounds = true

        actionButton.isBordered = false
        actionButton.alignment = .left
        actionButton.font = NSFont.systemFont(ofSize: 12.5)
        actionButton.contentTintColor = NSColor(Theme.muted)
        actionButton.target = self
        actionButton.action = #selector(actionClicked)
        actionButton.lineBreakMode = .byWordWrapping
        if let cell = actionButton.cell as? NSButtonCell {
            cell.wraps = true
            cell.lineBreakMode = .byWordWrapping
        }

        metaLabel.font = NSFont.systemFont(ofSize: 12.5)
        metaLabel.textColor = NSColor(Theme.muted)
        metaLabel.isBezeled = false
        metaLabel.drawsBackground = false
        metaLabel.lineBreakMode = .byWordWrapping
        metaLabel.maximumNumberOfLines = 0
        metaLabel.cell?.wraps = true
        metaLabel.cell?.isScrollable = false

        liveDot.wantsLayer = true
        liveDot.layer?.backgroundColor = NSColor(Theme.claude).cgColor
        liveDot.layer?.cornerRadius = 4

        toolHover.wantsLayer = true
        toolHover.layer?.cornerRadius = 6
        toolIcon.imageScaling = .scaleProportionallyDown
        toolChevron.imageScaling = .scaleProportionallyDown
        toolChevron.contentTintColor = NSColor(Theme.muted)

        addSubview(loadEarlierButton)
        addSubview(bubble)
        addSubview(avatar)
        addSubview(nameLabel)
        addSubview(timeLabel)
        addSubview(textView)
        addSubview(toolHover)
        addSubview(toolIcon)
        addSubview(actionButton)
        addSubview(metaLabel)
        addSubview(toolChevron)
        addSubview(liveDot)
        addSubview(diffCard)
    }

    private func apply(_ row: TranscriptItem) {
        hideAll()
        switch row {
        case .loadEarlier:
            loadEarlierButton.isHidden = false
        case .user(_, let text):
            showUser(text: text)
        case .paste(_, let text, let expanded):
            showPaste(text: text, expanded: expanded)
        case .assistantText(_, let text, let header):
            showAssistant(text: text, header: header)
        case .toolGroup(_, let summary, let cards, let header):
            showAction(title: summary, header: header, expanded: toolExpanded, icon: toolSymbol(for: cards.first))
        case .toolCall(_, let card, let label, let header):
            showAction(title: label, header: header, expanded: toolExpanded, icon: toolSymbol(for: card))
        case .toolDetail(_, let card):
            showDetail(MessageMetrics.detailText(card))
        case .edit(_, let card, let path, _, let header):
            showEdit(path: path, card: card, header: header)
        case .editDiff(_, let card):
            showEdit(path: card.filePath ?? card.detail, card: card, header: nil)
        case .notice(_, let text, let header), .failure(_, let text, let header):
            showAssistant(text: text, header: header)
        case .live(let action, let startedAt, let showsHeader):
            showLive(action: action, startedAt: startedAt, showsHeader: showsHeader)
        }
    }

    private func showUser(text: String) {
        sourceText = text
        bubble.isHidden = false
        textView.isHidden = text.isEmpty
        textView.textStorage?.setAttributedString(MessageAttributedText.make(text, projectPath: projectPath))
    }

    private func showPaste(text: String, expanded: Bool) {
        actionButton.isHidden = false
        actionButton.title = expanded ? "Pasted text" : "Pasted text"
        if expanded {
            sourceText = text
            textView.isHidden = false
            textView.textStorage?.setAttributedString(MessageAttributedText.make(text, projectPath: projectPath))
        }
    }

    private func showAssistant(text: String, header: TranscriptTurnHeader?) {
        sourceText = text
        showHeader(header)
        textView.isHidden = text.isEmpty
        if !text.isEmpty {
            textView.textStorage?.setAttributedString(MessageAttributedText.make(text, projectPath: projectPath))
        }
    }

    private func showAction(title: String, header: TranscriptTurnHeader?, expanded: Bool, icon: String) {
        showHeader(header)
        toolHover.isHidden = false
        toolIcon.isHidden = false
        toolChevron.isHidden = false
        metaLabel.isHidden = false
        metaLabel.stringValue = title
        metaLabel.font = NSFont.systemFont(ofSize: 12.5)
        metaLabel.textColor = NSColor(Theme.chatText)
        actionButton.isHidden = false
        actionButton.title = ""
        actionButton.frame = .zero
        toolIcon.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
        toolIcon.contentTintColor = NSColor(Theme.muted)
        let chevron = expanded ? "chevron.down" : "chevron.right"
        toolChevron.image = NSImage(systemSymbolName: chevron, accessibilityDescription: nil)
        updateHover()
    }

    private func showEdit(path: String, card: ChatCard, header: TranscriptTurnHeader?) {
        showHeader(header)
        diffCard.isHidden = false
        diffCard.apply(path: path, card: card, expanded: diffExpanded)
        diffCard.onToggleExpanded = { [weak self] in
            guard let self, let currentRow = self.currentRow else { return }
            self.onToggleDiff?(currentRow.id)
        }
    }

    private func showDetail(_ text: String) {
        sourceText = text
        textView.isHidden = text.isEmpty
        textView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.string = text
        textView.textColor = NSColor(Theme.chatText)
    }

    private func showLive(action: String, startedAt: Date, showsHeader: Bool) {
        if showsHeader {
            showHeader(TranscriptTurnHeader(timestamp: nil))
        }
        liveDot.isHidden = false
        metaLabel.isHidden = false
        metaLabel.stringValue = action + "  " + elapsed(from: startedAt)
        startShimmerIfNeeded()
    }

    private func showHeader(_ header: TranscriptTurnHeader?) {
        guard header != nil else { return }
        avatar.isHidden = false
        nameLabel.isHidden = false
        timeLabel.isHidden = header?.timestamp == nil
        timeLabel.stringValue = header?.timestamp.map { RelativeTime.string(from: $0) } ?? ""
        timeLabel.textColor = NSColor(Theme.muted)
    }

    private func hideAll() {
        sourceText = ""
        loadEarlierButton.isHidden = true
        bubble.isHidden = true
        avatar.isHidden = true
        nameLabel.isHidden = true
        timeLabel.isHidden = true
        textView.isHidden = true
        actionButton.isHidden = true
        actionButton.isEnabled = true
        metaLabel.isHidden = true
        metaLabel.font = NSFont.systemFont(ofSize: 12.5)
        metaLabel.textColor = NSColor(Theme.muted)
        metaLabel.lineBreakMode = .byWordWrapping
        metaLabel.maximumNumberOfLines = 0
        liveDot.isHidden = true
        toolIcon.isHidden = true
        toolChevron.isHidden = true
        toolHover.isHidden = true
        diffCard.isHidden = true
        hovering = false
        textView.font = NSFont.systemFont(ofSize: 13.5)
        textView.textColor = NSColor(Theme.chatText)
        stopShimmer()
    }

    private func layoutContents() {
        guard let currentRow else { return }
        let width = currentWidth > 1 ? currentWidth : bounds.width
        let contentWidth = MessageLayout.contentWidth(for: width)
        let contentX = MessageLayout.horizontalPadding + max(0, (width - MessageLayout.horizontalPadding * 2 - contentWidth) / 2)
        switch currentRow {
        case .loadEarlier:
            loadEarlierButton.frame = NSRect(x: contentX, y: 4, width: 140, height: 24)
        case .user:
            layoutUser(contentX: contentX, contentWidth: contentWidth)
        case .paste(_, _, let expanded):
            layoutPaste(expanded: expanded, contentX: contentX, width: width)
        case .toolGroup, .toolCall:
            layoutAction(contentX: contentX, width: width)
        case .edit, .editDiff:
            layoutEdit(contentX: contentX, width: width)
        case .live:
            layoutLive(contentX: contentX, width: width)
        case .toolDetail:
            layoutDetail(contentX: contentX, width: width)
        default:
            layoutAssistant(contentX: contentX, width: width)
        }
    }

    private func layoutUser(contentX: CGFloat, contentWidth: CGFloat) {
        let bubbleLayout = MessageMetrics.userBubble(text: sourceText, width: widthForLayout(), projectPath: projectPath)
        let textWidth = bubbleLayout.textWidth
        let textHeight = bubbleLayout.textHeight
        sizeTextContainer(width: textWidth, laidOut: true)
        let bubbleWidth = min(contentWidth, bubbleLayout.bubbleWidth)
        let bubbleHeight = bubbleLayout.bubbleHeight
        let bubbleX = contentX + contentWidth - bubbleWidth
        let bubbleY = MessageLayout.verticalPadding
        bubble.frame = NSRect(x: bubbleX, y: bubbleY, width: bubbleWidth, height: bubbleHeight)
        textView.frame = NSRect(
            x: bubbleX + MessageLayout.userBubbleInsetX,
            y: bubbleY + MessageLayout.userBubbleInsetY,
            width: min(textWidth, bubbleWidth - MessageLayout.userBubbleInsetX * 2),
            height: textHeight
        )
    }

    private func layoutPaste(expanded: Bool, contentX: CGFloat, width: CGFloat) {
        let textX = contentX + MessageLayout.avatarSize + MessageLayout.avatarGap
        let textWidth = MessageLayout.assistantTextWidth(for: width)
        actionButton.frame = NSRect(x: textX, y: MessageLayout.verticalPadding, width: textWidth, height: 22)
        guard expanded, !textView.isHidden else { return }
        let textHeight = MessageAttributedText.height(sourceText, width: textWidth, projectPath: projectPath)
        sizeTextContainer(width: textWidth, laidOut: true)
        textView.frame = NSRect(x: textX, y: MessageLayout.verticalPadding + 30, width: textWidth, height: textHeight)
    }

    private func layoutAssistant(contentX: CGFloat, width: CGFloat) {
        var cursor = topInset()
        let textX = layoutHeader(contentX: contentX, cursor: &cursor)
        if !textView.isHidden {
            let textWidth = MessageLayout.assistantTextWidth(for: width)
            let textHeight = MessageAttributedText.height(sourceText, width: textWidth, projectPath: projectPath)
            sizeTextContainer(width: textWidth, laidOut: true)
            if !avatar.isHidden { cursor += MessageLayout.headerGap }
            textView.frame = NSRect(x: textX, y: cursor, width: textWidth, height: textHeight)
        }
    }

    private func layoutAction(contentX: CGFloat, width: CGFloat) {
        var cursor = topInset()
        let textX = layoutHeader(contentX: contentX, cursor: &cursor)
        let textWidth = MessageLayout.assistantTextWidth(for: width)
        if !avatar.isHidden { cursor += MessageLayout.headerGap }
        let rowHeight = MessageLayout.toolRowHeight
        let iconSize: CGFloat = 13
        toolHover.frame = NSRect(x: textX, y: cursor, width: textWidth, height: rowHeight)
        toolIcon.frame = NSRect(x: textX, y: cursor + (rowHeight - iconSize) / 2, width: iconSize, height: iconSize)
        toolChevron.frame = NSRect(x: textX + textWidth - 12, y: cursor + (rowHeight - 12) / 2, width: 12, height: 12)
        let labelX = textX + iconSize + 6
        let labelWidth = max(40, textWidth - iconSize - 6 - 18)
        metaLabel.preferredMaxLayoutWidth = labelWidth
        metaLabel.lineBreakMode = .byTruncatingTail
        metaLabel.maximumNumberOfLines = 1
        metaLabel.frame = NSRect(x: labelX, y: cursor + 3, width: labelWidth, height: 18)
        actionButton.frame = toolHover.frame
        updateHover()
    }

    private func layoutEdit(contentX: CGFloat, width: CGFloat) {
        var cursor = topInset()
        let textX = layoutHeader(contentX: contentX, cursor: &cursor)
        let textWidth = MessageLayout.assistantTextWidth(for: width)
        if !avatar.isHidden { cursor += MessageLayout.headerGap }
        guard let currentRow else { return }
        let card: ChatCard
        switch currentRow {
        case .edit(_, let editCard, _, _, _), .editDiff(_, let editCard):
            card = editCard
        default:
            return
        }
        let height = MessageMetrics.diffCardHeight(
            card: card,
            header: false,
            width: width,
            top: 0,
            expanded: diffExpanded
        )
        diffCard.frame = NSRect(x: textX, y: cursor, width: textWidth, height: height)
    }

    private func layoutDetail(contentX: CGFloat, width: CGFloat) {
        let textX = contentX + MessageLayout.avatarSize + MessageLayout.avatarGap
        let textWidth = MessageLayout.assistantTextWidth(for: width)
        let textHeight = MessageAttributedText.plainHeight(sourceText, width: textWidth, fontSize: 12, monospaced: true)
        sizeTextContainer(width: textWidth, laidOut: true)
        textView.frame = NSRect(
            x: textX,
            y: topInset(),
            width: textWidth,
            height: textHeight
        )
    }

    private func layoutLive(contentX: CGFloat, width: CGFloat) {
        var cursor = MessageLayout.verticalPadding
        let textX = layoutHeader(contentX: contentX, cursor: &cursor)
        let textWidth = MessageLayout.assistantTextWidth(for: width)
        if !avatar.isHidden { cursor += MessageLayout.headerGap }
        let liveHeight = max(20, MessageAttributedText.plainHeight(metaLabel.stringValue, width: textWidth - 14, fontSize: 12.5))
        liveDot.frame = NSRect(x: textX, y: cursor + 6, width: 8, height: 8)
        metaLabel.preferredMaxLayoutWidth = textWidth - 14
        metaLabel.frame = NSRect(x: textX + 14, y: cursor, width: textWidth - 14, height: liveHeight)
        shimmer?.frame = bounds
    }

    @discardableResult
    private func layoutHeader(contentX: CGFloat, cursor: inout CGFloat) -> CGFloat {
        let textX = contentX + MessageLayout.avatarSize + MessageLayout.avatarGap
        if avatar.isHidden {
            return textX
        }
        avatar.frame = NSRect(x: contentX, y: cursor, width: MessageLayout.avatarSize, height: MessageLayout.avatarSize)
        nameLabel.frame = NSRect(x: textX, y: cursor, width: 70, height: MessageLayout.headerHeight)
        timeLabel.frame = NSRect(x: textX + 74, y: cursor, width: 80, height: MessageLayout.headerHeight)
        cursor += max(MessageLayout.headerHeight, MessageLayout.avatarSize)
        return textX
    }

    private func widthForLayout() -> CGFloat {
        currentWidth > 1 ? currentWidth : bounds.width
    }

    private func topInset() -> CGFloat {
        guard let currentRow else { return MessageLayout.verticalPadding }
        return MessageMetrics.topInset(for: currentRow, previous: previousRow)
    }

    private func isToolRowHit(_ point: NSPoint) -> Bool {
        !toolHover.isHidden && toolHover.frame.contains(point)
    }

    private func toolSymbol(for card: ChatCard?) -> String {
        guard let card else { return "wrench" }
        switch card.title {
        case "Bash": return "terminal"
        case "Read": return "doc.text"
        case "Write", "Edit", "MultiEdit": return "pencil"
        case "Grep", "Glob": return "magnifyingglass"
        default: return "wrench"
        }
    }

    private func updateHover() {
        toolHover.layer?.backgroundColor = hovering ? NSColor(Theme.card).cgColor : NSColor.clear.cgColor
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking {
            removeTrackingArea(tracking)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        updateHover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        updateHover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        hovering = false
        updateHover()
    }

    private func updateHover(at point: NSPoint) {
        hovering = isToolRowHit(point)
        updateHover()
    }

    private func sizeTextContainer(width: CGFloat, laidOut: Bool) {
        textView.textContainer?.containerSize = NSSize(width: max(40, width), height: .greatestFiniteMagnitude)
        if laidOut, let container = textView.textContainer {
            textView.layoutManager?.ensureLayout(for: container)
        }
    }

    func refreshLiveElapsed() {
        guard case .live(let action, let startedAt, _) = currentRow else { return }
        metaLabel.stringValue = action + "  " + elapsed(from: startedAt)
        needsLayout = true
    }

    private func elapsed(from startedAt: Date) -> String {
        let seconds = max(0, Int(Date().timeIntervalSince(startedAt)))
        if seconds < 60 { return "\(seconds)s" }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func startShimmerIfNeeded() {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let visible = window?.isVisible == true && !isHiddenOrHasHiddenAncestor
        guard !reduceMotion, visible else { return }
        let layer = shimmer ?? CAGradientLayer()
        layer.colors = [
            NSColor.clear.cgColor,
            NSColor(Theme.claude).withAlphaComponent(0.12).cgColor,
            NSColor.clear.cgColor,
        ]
        layer.startPoint = CGPoint(x: 0, y: 0.5)
        layer.endPoint = CGPoint(x: 1, y: 0.5)
        layer.locations = [0, 0.5, 1]
        layer.frame = bounds
        if layer.superlayer == nil {
            self.layer?.insertSublayer(layer, at: 0)
        }
        shimmer = layer
        if layer.animation(forKey: "shimmer") == nil {
            let animation = CABasicAnimation(keyPath: "locations")
            animation.fromValue = [-0.4, -0.2, 0]
            animation.toValue = [1, 1.2, 1.4]
            animation.duration = 1.4
            animation.repeatCount = .infinity
            layer.add(animation, forKey: "shimmer")
        }
    }

    private func stopShimmer() {
        shimmer?.removeAnimation(forKey: "shimmer")
        shimmer?.removeFromSuperlayer()
        shimmer = nil
    }
}

private final class AvatarBadgeView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(Theme.claude).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        let font = NSFont.systemFont(ofSize: 13, weight: .bold)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor(Theme.window),
        ]
        let text = "C" as NSString
        let size = text.size(withAttributes: attributes)
        text.draw(
            in: NSRect(
                x: (bounds.width - size.width) / 2,
                y: (bounds.height - font.capHeight) / 2 - (size.height - font.ascender - font.descender) / 2,
                width: size.width,
                height: size.height
            ),
            withAttributes: attributes
        )
    }
}
