import SwiftUI
import UniformTypeIdentifiers

struct WorkspaceView: View {
    @Bindable var model: AppModel

    var body: some View {
        GeometryReader { proxy in
            let leftWidth: CGFloat = model.leftPanelVisible ? 288 : 64
            let chatMin = model.isSplit ? ChatSplit.minPaneWidth * 2 + ChatSplit.dividerWidth : RightPanelLayout.minChatWidth
            let rightWidth = RightPanelLayout.clamped(
                model.rightPanelWidth,
                available: proxy.size.width,
                leftWidth: leftWidth,
                chatMinWidth: chatMin
            )
            HStack(spacing: 0) {
                if model.leftPanelVisible {
                    SidebarView(model: model, sidebar: model.sidebar)
                        .frame(width: 288)
                } else {
                    CollapsedSidebarRail(model: model)
                }
                ChatSplitContainer(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if model.rightPanelVisible {
                    SessionPanelView(
                        model: model,
                        width: rightWidth,
                        availableWidth: proxy.size.width,
                        leftWidth: leftWidth
                    )
                }
            }
        }
        .background(Theme.window)
        .sheet(isPresented: $model.showSettings) {
            SettingsView(model: model)
        }
        .sheet(isPresented: $model.showRulesEditor) {
            RulesEditorView(model: model)
        }
        .alert("Switch model?", isPresented: $model.showModelWarning) {
            Button("Cancel", role: .cancel) {
                model.pendingModelName = nil
            }
            Button("Switch") {
                Task { await model.confirmModelChange() }
            }
        } message: {
            Text("Switching models mid-chat resets the prompt cache.")
        }
        .alert("Compact this chat?", isPresented: $model.showCompactConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Compact") {
                Task { await model.confirmCompact() }
            }
        } message: {
            Text(CompactPolicy.warning)
        }
        .alert("Summarize this chat?", isPresented: $model.showNotesSummaryConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Summarize") {
                Task { await model.confirmNotesSummary() }
            }
        } message: {
            Text(NotesSummary.warning)
        }
        .alert("Send terminal output to Claude?", isPresented: $model.showTerminalShareConfirm) {
            Button("Cancel", role: .cancel) {
                model.terminalShareDraft = ""
            }
            Button("Send") {
                Task { await model.confirmTerminalShare() }
            }
        } message: {
            Text("The output can include login links or codes. Claude will see it in this chat.")
        }
    }
}

struct SidebarView: View {
    @Bindable var model: AppModel
    @Bindable var sidebar: SidebarStore
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Circle()
                    .fill(Color(red: 0.247, green: 0.435, blue: 0.400))
                    .frame(width: 36, height: 36)
                    .overlay(Text(initials).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white))
                VStack(alignment: .leading, spacing: 2) {
                    Text(sidebar.userName).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                    Text("Claude Code is connected").font(.system(size: 12.5)).foregroundStyle(Theme.muted)
                }
                Spacer()
                Button {
                    model.leftPanelVisible = false
                } label: {
                    Image(systemName: "sidebar.left")
                        .foregroundStyle(Theme.muted)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .help("Hide chats")
                Button {
                    model.startNewChat()
                } label: {
                    Image(systemName: "plus")
                        .frame(width: 32, height: 32)
                        .background(Theme.accentSoft)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.accent))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .help("New chat")
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)

            HStack(spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
                    TextField("Search chats", text: $sidebar.searchQuery)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                    Text("⌘K")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.muted)
                }
                .padding(.horizontal, 9)
                .frame(height: 32)
                .background(Theme.card)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke))
                .clipShape(RoundedRectangle(cornerRadius: 8))

                Menu {
                    Text("Group chats by")
                    groupingButton("Project", mode: .project)
                    groupingButton("Status", mode: .status)
                    groupingButton("My rules", mode: .rules)
                    Divider()
                    Button("Edit my rules…") { model.showRulesEditor = true }
                } label: {
                    Image(systemName: "square.3.layers.3d")
                        .frame(width: 32, height: 32)
                        .background(Theme.card)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .menuStyle(.borderlessButton)
                .help("Group chats")
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            .onChange(of: sidebar.focusSearch) { _, focused in
                if focused {
                    searchFocused = true
                    sidebar.focusSearch = false
                    model.focusSearch = false
                }
            }
            .onChange(of: sidebar.searchQuery) { _, query in
                model.searchQuery = query
            }

            SidebarSessionList(
                rows: sidebar.rows,
                onSelect: { session in
                    Task { await model.openSession(session) }
                },
                onToggleGroup: { model.toggleGroup($0) },
                onNextWaiting: { model.selectNextWaiting() }
            )
            .padding(.horizontal, 8)
            .padding(.bottom, 10)

            HStack {
                Button {
                    model.showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.plain)
                Spacer()
                Button("Add folder") { model.chooseFolder() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.muted)
            }
            .padding(12)
            .overlay(alignment: .top) { Divider().background(Theme.stroke) }
        }
        .background(Theme.sidebar)
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.stroke).frame(width: 1) }
    }

    private var initials: String {
        let parts = sidebar.userName.split(separator: " ")
        let letters = parts.prefix(2).compactMap { $0.first }
        return letters.isEmpty ? "U" : String(letters)
    }

    private func groupingButton(_ title: String, mode: GroupingMode) -> some View {
        Button {
            model.setGroupingMode(mode)
        } label: {
            HStack {
                Text(title)
                if sidebar.groupingMode == mode {
                    Image(systemName: "checkmark")
                }
            }
        }
    }

}

struct CollapsedSidebarRail: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 10) {
            Circle()
                .fill(Color(red: 0.247, green: 0.435, blue: 0.400))
                .frame(width: 36, height: 36)
                .overlay(Text(initials).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white))
            Button {
                model.leftPanelVisible = true
            } label: {
                Image(systemName: "sidebar.left")
                    .frame(width: 38, height: 38)
            }
            .help("Show chats")
            Button {
                model.startNewChat()
            } label: {
                Image(systemName: "plus")
                    .frame(width: 38, height: 38)
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.stroke))
            }
            .help("New chat")
            if !model.sidebar.needsYou.isEmpty {
                Button {
                    model.selectNextWaiting()
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "bell")
                        Text("\(model.sidebar.needsYou.count)")
                    }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.wait)
                    .frame(width: 38, height: 38)
                    .background(Theme.waitBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                }
                .help("\(model.sidebar.needsYou.count) chats need you")
            }
            Rectangle().fill(Theme.stroke).frame(width: 26, height: 1)
            ForEach(model.sidebar.chatGroups) { group in
                Button {
                    model.leftPanelVisible = true
                } label: {
                    Text(groupShortName(group.name))
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 38, height: 38)
                        .background(Theme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                }
                .help(group.name)
            }
            Spacer()
            Button {
                model.showSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .help("Settings")
        }
        .buttonStyle(.plain)
        .padding(.vertical, 14)
        .frame(width: 64)
        .background(Theme.sidebar)
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.stroke).frame(width: 1) }
    }

    private var initials: String {
        let parts = model.userName.split(separator: " ")
        let letters = parts.prefix(2).compactMap { $0.first }
        return letters.isEmpty ? "U" : String(letters)
    }

    private func groupShortName(_ name: String) -> String {
        guard let first = name.first else { return "?" }
        let second = name.dropFirst().first.map(String.init) ?? ""
        return String(first).uppercased() + second
    }
}

struct ChatSplitContainer: View {
    @Bindable var model: AppModel
    @State private var dragStartRatio: CGFloat?
    @State private var dragRatio: CGFloat?

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                ForEach(Array(model.panes.enumerated()), id: \.element.id) { index, pane in
                    ChatView(model: model, paneId: pane.id)
                        .frame(width: paneWidth(index: index, total: proxy.size.width))
                    if index < model.panes.count - 1 {
                        splitDivider(total: proxy.size.width)
                    }
                }
            }
        }
    }

    private var displayedRatio: CGFloat {
        dragRatio ?? model.splitRatio
    }

    private func paneWidth(index: Int, total: CGFloat) -> CGFloat {
        guard model.panes.count > 1 else { return total }
        let available = max(0, total - ChatSplit.dividerWidth)
        if index == 0 {
            return available * displayedRatio
        }
        return available * (1 - displayedRatio)
    }

    private func splitDivider(total: CGFloat) -> some View {
        Rectangle()
            .fill(Theme.stroke)
            .frame(width: ChatSplit.dividerWidth)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        if dragStartRatio == nil {
                            dragStartRatio = displayedRatio
                        }
                        let start = dragStartRatio ?? displayedRatio
                        let available = max(1, total - ChatSplit.dividerWidth)
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            dragRatio = ChatSplit.clampedRatio(start + value.translation.width / available)
                        }
                    }
                    .onEnded { _ in
                        if let dragRatio {
                            model.resizeSplit(to: dragRatio)
                        }
                        dragRatio = nil
                        dragStartRatio = nil
                    }
            )
            .onHover { hovering in
                if hovering {
                    NSCursor.resizeLeftRight.set()
                } else {
                    NSCursor.arrow.set()
                }
            }
    }
}

struct ChatView: View {
    @Bindable var model: AppModel
    var paneId: UUID
    @State private var dropTargeted = false

    var body: some View {
        let pane = model.paneViewState(paneId)
        let focused = model.focusedPaneId == paneId
        VStack(spacing: 0) {
            if pane.isExternal || pane.awaitingContinue {
                TerminalSessionView(model: model, paneId: paneId)
            } else if pane.isNewChatCanvas {
                NewChatCanvas(model: model, paneId: paneId)
            } else {
                ChatHeader(model: model, paneId: paneId)
                transcript(pane)
                if pane.canSend {
                    composer(pane)
                }
            }
        }
        .background(Theme.window)
        .overlay {
            if model.isSplit {
                Rectangle()
                    .stroke(focused ? Theme.accent.opacity(0.7) : Color.clear, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 0)
                    .fill(Theme.accentSoft)
                    .overlay {
                        Text("Drop files to add their paths")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Theme.card)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: DroppedFileLoader.acceptedTypes, isTargeted: $dropTargeted) { providers in
            handleFileDrop(providers)
        }
        .overlay(alignment: .topTrailing) {
            if !model.isSplit && (pane.isExternal || pane.awaitingContinue || pane.isNewChatCanvas) {
                HStack(spacing: 4) {
                    Button {
                        model.focusPane(paneId)
                        model.splitChat()
                    } label: {
                        Image(systemName: "rectangle.split.2x1")
                            .foregroundStyle(Theme.muted)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .help("Split chats")
                    if !model.rightPanelVisible && focused {
                        RightPanelToggle(model: model, help: "Show panel")
                    }
                }
                .padding(.top, 12)
                .padding(.trailing, 16)
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded {
            model.focusPane(paneId)
        })
    }

    private func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        guard model.paneViewState(paneId).canSend else { return false }
        model.focusPane(paneId)
        DroppedFileLoader.load(providers) { urls in
            model.insertDroppedFiles(urls, paneId: paneId)
        }
        return true
    }

    private func transcript(_ pane: ChatPaneViewState) -> some View {
        VirtualMessageList(
            messages: pane.messages,
            liveText: pane.visibleLiveText,
            canLoadEarlier: pane.canLoadEarlierHistory,
            sessionKey: pane.chatId,
            isWorking: pane.isWorking,
            turnStartedAt: pane.turnStartedAt,
            style: model.transcriptStyle,
            projectPath: pane.transcriptProjectPath,
            expandedGroups: pane.expandedGroups,
            expandedCalls: pane.expandedCalls,
            expandedPastes: pane.expandedPastes,
            onLoadEarlier: { Task { await model.loadEarlierHistory(paneId: paneId) } },
            onToggleGroup: { model.toggleExpandedGroup($0, paneId: paneId) },
            onToggleCall: { model.toggleExpandedCall($0, paneId: paneId) },
            onTogglePaste: { model.toggleExpandedPaste($0, paneId: paneId) }
        )
    }

    private func composer(_ pane: ChatPaneViewState) -> some View {
        VStack(spacing: 12) {
            if let plan = pane.pendingPlan {
                PlanCard(plan: plan) { decision in
                    model.focusPane(paneId)
                    Task { await model.answerPermission(decision) }
                }
                .id(pane.pendingPermission?.id ?? plan.plan)
            } else if !pane.pendingQuestions.isEmpty, let permission = pane.pendingPermission {
                QuestionCard(questions: pane.pendingQuestions) { answers in
                    model.focusPane(paneId)
                    Task { await model.answerPermission(.answerQuestions(answers)) }
                } onSkip: {
                    model.focusPane(paneId)
                    Task { await model.answerPermission(.deny) }
                }
                .id(permission.id)
            } else if let permission = pane.pendingPermission {
                PermissionCard(request: permission) { decision in
                    model.focusPane(paneId)
                    Task { await model.answerPermission(decision) }
                }
                .id(permission.id)
            } else if !pane.pendingShellCommands.isEmpty {
                ShellCommandCard(commands: pane.pendingShellCommands) { command in
                    model.focusPane(paneId)
                    Task { await model.runSuggestedShellCommand(command) }
                }
            }
            ComposerBar(
                model: model,
                paneId: paneId,
                placeholder: pane.isShellDraft ? "Shell command" : "Message Claude"
            )
            if pane.queuedCount > 0 {
                Text("\(pane.queuedCount) message queued")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
            }
        }
        .padding(.horizontal, model.isSplit ? 16 : 24)
        .padding(.vertical, 14)
        .background(Theme.sidebar)
        .overlay(alignment: .top) { Rectangle().fill(Theme.stroke).frame(height: 1) }
    }
}

struct NewChatCanvas: View {
    @Bindable var model: AppModel
    var paneId: UUID

    private var pane: ChatPaneViewState { model.paneViewState(paneId) }

    var body: some View {
        VStack {
            if model.isSplit {
                ChatHeader(model: model, paneId: paneId)
            }
            Spacer()
            VStack(spacing: 14) {
                Text("What is on duty today?")
                    .font(.system(size: model.isSplit ? 22 : 28, weight: .semibold))
                    .foregroundStyle(Theme.text)
                ComposerBar(
                    model: model,
                    paneId: paneId,
                    placeholder: pane.isShellDraft ? "Shell command" : "Describe a task, or paste a file or an image",
                    tall: true
                )
            }
            .frame(maxWidth: 680)
            .padding(.horizontal, model.isSplit ? 20 : 56)
            .padding(.bottom, 60)
            Spacer()
        }
    }
}

struct ComposerBar: View {
    @Bindable var model: AppModel
    var paneId: UUID
    var placeholder: String
    var tall = false

    private var focused: Bool { model.focusedPaneId == paneId }
    private var pane: ChatPaneViewState { model.paneViewState(paneId) }

    var body: some View {
        VStack(spacing: 10) {
            if focused && model.slashPaletteVisible {
                SlashPaletteView(model: model)
            }
            VStack(alignment: .leading, spacing: 8) {
                TextField(placeholder, text: draftBinding, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: tall ? 15 : 14))
                    .lineLimit(tall ? 3...8 : 1...6)
                    .onSubmit { Task { await model.sendDraft(paneId: paneId) } }
                    .onKeyPress(.upArrow) { handlePaletteKey { model.moveSlashSelection(-1) } }
                    .onKeyPress(.downArrow) { handlePaletteKey { model.moveSlashSelection(1) } }
                    .onKeyPress(.escape) { handlePaletteKey { model.dismissSlashPalette() } }
                    .onKeyPress(.return) {
                        handlePaletteKey {
                            model.applySlashSelection()
                        }
                    }
                HStack {
                    Spacer()
                    Text("⌘↵")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.muted)
                    sendButton
                }
            }
            .padding(12)
            .background(Theme.card)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.stroke))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .onPasteCommand(of: DroppedFileLoader.acceptedTypes) { _ in
                _ = model.insertPasteboardFiles(paneId: paneId)
            }

            HStack {
                Spacer()
                folderMenu
                modeMenu
                ModelMenu(model: model, paneId: paneId)
            }
        }
        .onTapGesture {
            model.focusPane(paneId)
        }
        .onDrop(of: DroppedFileLoader.acceptedTypes, isTargeted: nil) { providers in
            guard pane.canSend else { return false }
            model.focusPane(paneId)
            DroppedFileLoader.load(providers) { urls in
                model.insertDroppedFiles(urls, paneId: paneId)
            }
            return true
        }
    }

    private var draftBinding: Binding<String> {
        Binding(
            get: { pane.draft },
            set: { model.setDraft($0, paneId: paneId) }
        )
    }

    @ViewBuilder
    private var sendButton: some View {
        let button = Button {
            Task { await model.sendDraft(paneId: paneId) }
        } label: {
            Image(systemName: "arrow.up")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Theme.accent)
                .clipShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        if focused {
            button.keyboardShortcut(.return, modifiers: .command)
        } else {
            button
        }
    }

    private func handlePaletteKey(_ action: () -> Void) -> KeyPress.Result {
        guard focused, model.slashPaletteVisible else { return .ignored }
        action()
        return .handled
    }

    private var folderMenu: some View {
        Menu(model.selectedFolder?.lastPathComponent ?? "Folder") {
            ForEach(model.folders, id: \.path) { folder in
                Button(folder.lastPathComponent) {
                    model.focusPane(paneId)
                    model.selectFolder(folder)
                }
            }
        }
        .menuStyle(.borderlessButton)
    }

    private var modeMenu: some View {
        Menu(modeTitle) {
            Button("Ask before edits") {
                model.focusPane(paneId)
                model.updatePermissionMode("default")
            }
            Button("Plan") {
                model.focusPane(paneId)
                model.updatePermissionMode("plan")
            }
            Button("Accept edits") {
                model.focusPane(paneId)
                model.updatePermissionMode("acceptEdits")
            }
        }
        .menuStyle(.borderlessButton)
    }

    private var modeTitle: String {
        switch pane.permissionMode {
        case "plan": return "Plan"
        case "acceptEdits": return "Accept edits"
        default: return "Ask before edits"
        }
    }
}

struct RightPanelToggle: View {
    @Bindable var model: AppModel
    var help: String

    var body: some View {
        Button {
            model.rightPanelVisible.toggle()
        } label: {
            Image(systemName: "sidebar.right")
                .foregroundStyle(Theme.muted)
                .frame(width: 32, height: 32)
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

struct ChatHeader: View {
    @Bindable var model: AppModel
    var paneId: UUID

    private var focused: Bool { model.focusedPaneId == paneId }

    var body: some View {
        let pane = model.paneViewState(paneId)
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(pane.session?.title ?? "New chat")
                    .font(.system(size: model.isSplit ? 15 : 18, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(subtitle(for: pane))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.muted)
            }
            Spacer()
            if pane.isWorking {
                Button {
                    Task { await model.interruptWorkingSessions() }
                } label: {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 2).fill(Color(red: 1, green: 0.54, blue: 0.54)).frame(width: 9, height: 9)
                        Text("Stop all")
                    }
                    .font(.system(size: 12.5, weight: .medium))
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(Theme.card)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
            Button("Compact") {
                model.focusPane(paneId)
                model.requestCompact()
            }
                .disabled(!pane.canSend)
                .buttonStyle(.plain)
                .foregroundStyle(Theme.muted)
            Button {
                model.focusPane(paneId)
                Task { await model.continueInTerminal(paneId: paneId) }
            } label: {
                Image(systemName: "terminal")
                    .foregroundStyle(Theme.muted)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .disabled(!pane.canOpenInTerminal)
            .help("Continue in Terminal")
            Button {
                model.focusPane(paneId)
                model.toggleSplit()
            } label: {
                Image(systemName: model.isSplit ? "rectangle.split.2x1.fill" : "rectangle.split.2x1")
                    .foregroundStyle(Theme.muted)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .help(model.isSplit ? "Close split" : "Split chats")
            if model.isSplit {
                Button {
                    model.closePane(paneId)
                } label: {
                    Image(systemName: "xmark")
                        .foregroundStyle(Theme.muted)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .help("Close pane")
            }
            if focused && !model.rightPanelVisible {
                RightPanelToggle(model: model, help: "Show panel")
            }
        }
        .padding(.horizontal, model.isSplit ? 16 : 24)
        .padding(.vertical, model.isSplit ? 12 : 16)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.stroke).frame(height: 1) }
        .onTapGesture {
            model.focusPane(paneId)
        }
    }

    private func subtitle(for pane: ChatPaneViewState) -> String {
        let folder = pane.session.map { URL(fileURLWithPath: $0.cwd).lastPathComponent }
            ?? model.selectedFolder?.lastPathComponent
            ?? ""
        let branch = pane.session?.gitBranch
        return [folder, branch].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct MessageRow: View {
    let message: ChatMessage

    var body: some View {
        if message.role == "user" {
            HStack {
                Spacer(minLength: 80)
                FormattedMessageText(text: message.text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(Theme.accentSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .frame(maxWidth: 520, alignment: .trailing)
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Theme.claude)
                    .frame(width: 28, height: 28)
                    .overlay(Text("C").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.window))
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Text("Claude")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Theme.claude)
                        if let timestamp = message.timestamp {
                            Text(RelativeTime.string(from: timestamp))
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.muted)
                        }
                    }
                    if !message.text.isEmpty {
                        FormattedMessageText(text: message.text)
                            .frame(maxWidth: 700, alignment: .leading)
                    }
                    ForEach(message.cards) { card in
                        ToolChip(card: card)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct ToolChip: View {
    let card: ChatCard

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.ok)
            Text(card.title)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.text)
            Text(card.detail)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(Theme.card)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.stroke))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct TerminalSessionView: View {
    @Bindable var model: AppModel
    var paneId: UUID

    private var pane: ChatPaneViewState { model.paneViewState(paneId) }

    var body: some View {
        VStack(spacing: 20) {
            if model.isSplit {
                ChatHeader(model: model, paneId: paneId)
            }
            Spacer()
            Image(systemName: "terminal")
                .font(.system(size: 28))
                .foregroundStyle(Theme.muted)
                .frame(width: 60, height: 60)
                .background(Theme.card)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            Text(pane.isExternal ? "Open in Terminal" : "Terminal session closed")
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(Theme.text)
            Text(pane.isExternal
                 ? "This session is open in Terminal. Close it there to continue here."
                 : "This Terminal session is closed. Continue here or work in a copy.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 540)
            HStack {
                if pane.isExternal {
                    Button("Work in a copy") {
                        model.focusPane(paneId)
                        Task { await model.workInCopy() }
                    }
                } else if pane.awaitingContinue {
                    Button("Continue here") {
                        model.focusPane(paneId)
                        Task { await model.continueHere() }
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Work in a copy") {
                        model.focusPane(paneId)
                        Task { await model.workInCopy() }
                    }
                }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

enum RelativeTime {
    static func string(from date: Date, now: Date = Date()) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 45 { return "now" }
        if seconds < 3600 { return "\(seconds / 60)m" }
        if seconds < 86400 { return "\(seconds / 3600)h" }
        return "\(seconds / 86400)d"
    }
}
