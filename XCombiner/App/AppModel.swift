import AppKit
import Foundation
import Observation

enum AppScreen: Equatable {
    case install
    case login
    case folder
    case workspace
}

private struct QueuedPrompt {
    let chatId: String
    let text: String
}

@MainActor
@Observable
final class AppModel {
    var screen: AppScreen = .install
    var cliPath: String?
    var cliVersion: String = ""
    var cliWarning: String?
    var userName: String = NSFullUserName()
    var folders: [URL] = []
    var selectedFolder: URL?
    var sessions: [SessionSummary] = []
    var selectedSessionId: String? {
        didSet {
            guard selectedSessionId != oldValue else { return }
            sidebar.selectedSessionId = selectedSessionId
        }
    }
    var panes: [ChatPane] = []
    var focusedPaneId = UUID()
    var splitRatio = ChatSplit.defaultRatio
    var messages: [ChatMessage] = []
    var visibleMessages: [ChatMessage] = []
    var draft: String = "" {
        didSet {
            guard draft != oldValue else { return }
            persistSelectedDraft()
            syncSlashPalette()
        }
    }
    var slashPaletteVisible = false
    var slashPaletteDismissed = false
    var slashPaletteTab: SlashPaletteTab = .commands
    var slashSelection = 0
    var slashCatalog = SessionCatalog.empty
    var slashCatalogLoading = false
    var slashCatalogError: String?
    var slashCatalogSessionKey: String?
    var slashCatalogLoaded = false
    var slashCatalogTaskRunning = false
    var liveText: String = ""
    var pendingPermission: PermissionRequest?
    var pendingQuestions: [UserQuestion] = []
    var pendingPlan: PlanApproval?
    var trustFolder: URL?
    var errorMessage: String?
    var isBusy = false
    var concurrentLimit = 5
    var idleTimeoutMinutes = IdleTimeoutPolicy.defaultMinutes
    var modelName = "haiku"
    var availableModels: [CatalogModel] = ModelCatalog.fallback
    var availableModelsFolder: String?
    var availableModelsLoading = false
    var effort = "low"
    var permissionMode = "default"
    var alwaysAllowRules: [AlwaysAllowRule] = []
    var showSettings = false
    var usageSnapshot: UsageSnapshot?
    var isLoadingUsage = false
    var usageLoadError: String?
    var showModelWarning = false
    var pendingModelName: String?
    var showCompactConfirm = false
    var canLoadEarlierHistory = false
    var isWorking = false
    var awaitingContinue = false
    var queuedCount = 0
    var searchQuery = "" {
        didSet {
            guard searchQuery != oldValue else { return }
            rebuildSidebar()
        }
    }
    var focusSearch = false {
        didSet {
            guard focusSearch != oldValue else { return }
            sidebar.focusSearch = focusSearch
        }
    }
    var groupingMode: GroupingMode = .project
    var groupingRules: [GroupingRule] = []
    var unmatchedPlacement: UnmatchedPlacement = .project
    var showRulesEditor = false
    var leftPanelVisible = true
    var rightPanelVisible = true
    var rightPanelTab = "Files"
    var rightPanelWidth = RightPanelLayout.minWidth
    var notesText = ""
    var isSummarizingNotes = false
    var showNotesSummaryConfirm = false
    var showNotesSummaryPreview = false
    var notesSummaryDraft = ""
    let terminal = TerminalSession()
    var terminalOutputReady = false
    var showTerminalShareConfirm = false
    var terminalShareDraft = ""
    var collapsedGroups: Set<String> = [] {
        didSet {
            guard collapsedGroups != oldValue else { return }
            sidebar.collapsedGroups = collapsedGroups
        }
    }
    var transcriptStyle: TranscriptStyle = .compact
    var actionNotificationsEnabled = true
    var turnStartedAt: Date?
    var expandedGroups: Set<String> = []
    var expandedCalls: Set<String> = []
    var expandedPastes: Set<String> = []
    var transcriptProjectPath = ""
    var visibleSessions: [SessionSummary] = []
    var needsYou: [SessionSummary] = []
    var chatGroups: [ChatGroup] = []
    let sidebar = SidebarStore()

    init() {
        let chatId = ChatSplit.newChatId()
        let pane = ChatPane(id: UUID(), chatId: chatId)
        panes = [pane]
        focusedPaneId = pane.id
        chats[chatId] = ChatRuntime(
            sessionId: nil,
            cwd: URL(fileURLWithPath: "/"),
            modelName: modelName,
            effort: effort,
            permissionMode: permissionMode
        )
    }

    var isSplit: Bool { panes.count > 1 }

    var visibleSessionIds: Set<String> {
        ChatSplitLayout.visibleSessionIds(in: panes)
    }

    var client: (any AgentClient)?
    private var agentsClient: AgentsJSONClient?
    var chats: [String: ChatRuntime] = [:]
    private var keyToChatId: [String: String] = [:]
    private var eventTasks: [String: Task<Void, Never>] = [:]
    private var pollTask: Task<Void, Never>?
    private var idleTask: Task<Void, Never>?
    private var flushTask: Task<Void, Never>?
    private var queuedSends: [QueuedPrompt] = []
    private var previouslyExternalIds: Set<String> = []
    private var ownedSessionIds: Set<String> = []
    let trustStore = FolderTrustStore()
    private let groupingStore = GroupingStore()
    private let notesStore = NotesStore()
    private let alwaysAllowStore = AlwaysAllowStore()
    private let actionNotifier = ActionNotifier()
    private let folderDefaultsKey = "workingFolderPaths"

    var currentSessionIsExternal: Bool {
        sessions.first { $0.sessionId == selectedSessionId }?.isExternal == true
    }

    var canSend: Bool {
        !currentSessionIsExternal && !awaitingContinue
    }

    func rebuildSidebar() {
        let nextVisible = sessions.filter { session in
            let project = folders.first { $0.path == session.cwd }?.lastPathComponent ?? session.cwd
            return SessionSearch.matches(session, query: searchQuery, projectName: project)
        }
        let nextNeedsYou = NeedsYouNavigation.waitingSessions(from: nextVisible)
        let nextGroups = ChatGrouping.groups(
            sessions: nextVisible,
            folders: folders,
            mode: groupingMode,
            rules: groupingRules,
            unmatched: unmatchedPlacement
        )
        if nextVisible != visibleSessions { visibleSessions = nextVisible }
        if nextNeedsYou != needsYou { needsYou = nextNeedsYou }
        if nextGroups != chatGroups { chatGroups = nextGroups }
        publishSidebar()
        publishActionNotifications()
    }

    func openSessionFromNotification(_ sessionId: String) {
        rememberDraft(for: selectedSessionId)
        if let session = sessions.first(where: { $0.sessionId == sessionId }) {
            selectedSessionId = sessionId
            Task { await openSession(session) }
            return
        }
        guard let chat = chats[sessionId] else { return }
        selectedSessionId = sessionId
        Task {
            await openSession(SessionSummary(
                sessionId: sessionId,
                title: "New chat",
                cwd: chat.cwd.path,
                gitBranch: nil,
                lastModified: Date(),
                status: chat.status,
                isExternal: false,
                waitingFor: chat.waitingFor
            ))
        }
    }

    func answerPermissionFromNotification(sessionId: String, action: String, requestId: String?) async {
        guard let decision = ActionNotificationPolicy.decision(for: action) else { return }
        guard let chat = chats[sessionId], let request = chat.pendingPermission else {
            openSessionFromNotification(sessionId)
            return
        }
        if let requestId, request.id != requestId {
            openSessionFromNotification(sessionId)
            return
        }
        if !chat.pendingQuestions.isEmpty || chat.pendingPlan != nil {
            openSessionFromNotification(sessionId)
            return
        }
        await answerPermission(decision, sessionId: sessionId)
    }

    func resizeRightPanel(to width: CGFloat, available: CGFloat, leftWidth: CGFloat) {
        let chatMin = isSplit ? ChatSplit.minPaneWidth * 2 + ChatSplit.dividerWidth : RightPanelLayout.minChatWidth
        rightPanelWidth = RightPanelLayout.clamped(width, available: available, leftWidth: leftWidth, chatMinWidth: chatMin)
        UserDefaults.standard.set(Double(rightPanelWidth), forKey: "rightPanelWidth")
    }

    func setActionNotificationsEnabled(_ enabled: Bool) {
        actionNotificationsEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "actionNotificationsEnabled")
        if enabled {
            Task { await actionNotifier.requestAuthorizationIfNeeded() }
        }
        publishActionNotifications()
    }

    func publishSidebar() {
        if sidebar.userName != userName { sidebar.userName = userName }
        if sidebar.searchQuery != searchQuery { sidebar.searchQuery = searchQuery }
        if sidebar.focusSearch != focusSearch { sidebar.focusSearch = focusSearch }
        if sidebar.groupingMode != groupingMode { sidebar.groupingMode = groupingMode }
        if sidebar.needsYou != needsYou { sidebar.needsYou = needsYou }
        if sidebar.chatGroups != chatGroups { sidebar.chatGroups = chatGroups }
        if sidebar.collapsedGroups != collapsedGroups { sidebar.collapsedGroups = collapsedGroups }
        if sidebar.selectedSessionId != selectedSessionId { sidebar.selectedSessionId = selectedSessionId }
        if sidebar.visibleSessionIds != visibleSessionIds { sidebar.visibleSessionIds = visibleSessionIds }
    }

    var changedFiles: [SessionFile] {
        SessionFileIndex.changedFiles(in: messages)
    }

    var visibleLiveText: String {
        TranscriptFilter.visibleText(liveText, role: "assistant")
    }

    var selectedSession: SessionSummary? {
        sessions.first { $0.sessionId == selectedSessionId }
    }

    var isNewChatCanvas: Bool {
        guard visibleMessages.isEmpty && visibleLiveText.isEmpty else { return false }
        if selectedSessionId == nil { return true }
        return sessions.contains { $0.sessionId == selectedSessionId } == false
    }

    func bootstrap() async {
        userName = NSFullUserName()
        publishSidebar()
        await Task.detached(priority: .userInitiated) {
            ProcessPath.prepareLoginPath()
        }.value
        restoreFolders()
        restoreGrouping()
        restoreTranscriptStyle()
        restoreActionNotifications()
        restoreRightPanelWidth()
        restoreSplitRatio()
        alwaysAllowRules = alwaysAllowStore.rules()
        await actionNotifier.prepare()
        guard let path = CLILocator().locate() else {
            screen = .install
            return
        }
        cliPath = path
        do {
            try await applyCLIStatus(path: path)
            if screen == .install { return }
            try startClient(cliPath: path)
            startPolling()
            await openRestoredWorkspaceIfNeeded()
        } catch {
            errorMessage = "Claude Code could not be checked."
            screen = .install
        }
    }

    func login(console: Bool) async {
        guard let cliPath else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try ClaudeAuth(cliPath: cliPath).login(console: console)
            await bootstrap()
        } catch {
            errorMessage = "Login did not finish."
        }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        addFolder(url)
    }

    func addFolder(_ url: URL) {
        if !folders.contains(url) { folders.append(url) }
        persistFolders()
        selectFolder(url)
    }

    func selectFolder(_ url: URL) {
        selectedFolder = url
        if let chatId = currentChatId(), ChatSplit.isPlaceholder(chatId) {
            updateChat(chatId) { runtime in
                if runtime.sessionId == nil { runtime.cwd = url }
            }
        }
        if trustStore.isTrusted(url) {
            Task { await openFolder(url) }
        } else {
            trustFolder = url
        }
    }

    func confirmTrust() async {
        guard let trustFolder else { return }
        trustStore.trust(trustFolder)
        self.trustFolder = nil
        await openFolder(trustFolder)
    }

    func openFolder(_ url: URL) async {
        selectedFolder = url
        screen = .workspace
        await refreshSessions()
        await loadAvailableModels()
    }

    func refreshSessions() async {
        guard let client else { return }
        do {
            let agents = try await agentsClient?.fetch() ?? []
            var combined: [SessionSummary] = []
            for folder in folders where trustStore.isTrusted(folder) {
                let listed = try await client.listSessions(in: folder, limit: 50, offset: 0)
                combined.append(contentsOf: listed.map { markExternal($0, agents: agents) })
            }
            let next = combined.sorted { $0.lastModified > $1.lastModified }
            if next != sessions {
                sessions = next
            }
            applyLiveStatuses()
            rememberExternalClosures()
            rebuildSidebar()
        } catch {
            errorMessage = "Past chats could not be loaded. \(error.localizedDescription)"
        }
    }

    func sessions(in folder: URL) -> [SessionSummary] {
        visibleSessions.filter { $0.cwd == folder.path }
    }

    func rememberDraft(for chatId: String?) {
        if let chatId {
            updateChat(chatId) { $0.draft = draft }
            return
        }
        updateSelected { $0.draft = draft }
    }

    func openSession(_ session: SessionSummary) async {
        persistSelectedDraft()
        saveNotes()
        switch ChatSplitLayout.opening(chatId: session.sessionId, panes: panes, focusedPaneId: focusedPaneId) {
        case .focus(let paneId):
            focusedPaneId = paneId
        case .replace(let paneId, let chatId):
            assignChat(chatId, to: paneId)
        }
        selectedSessionId = session.sessionId
        selectedFolder = folders.first { $0.path == session.cwd } ?? selectedFolder
        if chats[session.sessionId] == nil {
            var chat = makeChat(cwd: URL(fileURLWithPath: session.cwd), sessionId: session.sessionId)
            chat.awaitingContinue = !session.isExternal && previouslyExternalIds.contains(session.sessionId)
            chats[session.sessionId] = chat
            publishSelection()
            guard let client else { return }
            do {
                try await loadLatestHistory(chatId: session.sessionId, client: client)
            } catch {
                errorMessage = "This chat could not be opened."
            }
        }
        pruneUnusedPlaceholderChats()
        publishSelection()
        loadNotes()
        publishSidebar()
    }

    func loadEarlierHistory() async {
        await loadEarlierHistory(paneId: focusedPaneId)
    }

    func loadEarlierHistory(paneId: UUID) async {
        guard let chatId = paneChatId(paneId), var chat = chats[chatId], chat.canLoadEarlierHistory, let client else { return }
        let offset = HistoryPaging.earlierOffset(currentStart: chat.historyStartOffset)
        do {
            let page = try await client.loadMessages(
                sessionId: chatId,
                in: chat.cwd,
                limit: chat.historyStartOffset - offset,
                offset: offset
            )
            chat.messages.insert(contentsOf: page, at: 0)
            chat.historyStartOffset = offset
            chat.canLoadEarlierHistory = chat.historyStartOffset > 0
            chats[chatId] = chat
            publishSelection()
        } catch {
            errorMessage = "Earlier messages could not be loaded."
        }
    }

    func startNewChat() {
        persistSelectedDraft()
        saveNotes()
        let chatId = ChatSplit.newChatId()
        chats[chatId] = makeChat(cwd: selectedFolder ?? folders.first ?? URL(fileURLWithPath: "/"), sessionId: nil)
        assignChat(chatId, to: focusedPaneId)
        pruneUnusedPlaceholderChats()
        selectedSessionId = nil
        draft = ""
        notesText = ""
        publishSelection()
        publishSidebar()
    }

    func setGroupingMode(_ mode: GroupingMode) {
        groupingMode = mode
        persistGrouping()
        rebuildSidebar()
    }

    func persistGrouping() {
        groupingStore.save(GroupingSnapshot(mode: groupingMode, rules: groupingRules, unmatched: unmatchedPlacement))
        rebuildSidebar()
    }

    func addGroupingRule() {
        groupingRules.append(GroupingRule())
        persistGrouping()
    }

    func moveGroupingRule(id: UUID, direction: Int) {
        guard let index = groupingRules.firstIndex(where: { $0.id == id }) else { return }
        let target = index + direction
        guard groupingRules.indices.contains(target) else { return }
        groupingRules.swapAt(index, target)
        persistGrouping()
    }

    func deleteGroupingRule(id: UUID) {
        groupingRules.removeAll { $0.id == id }
        persistGrouping()
    }

    func matchingRuleCount(_ rule: GroupingRule) -> Int {
        sessions.filter { session in
            guard session.status != .waiting else { return false }
            let project = ChatGrouping.projectName(for: session, folders: folders)
            return ChatGrouping.matchingRule(for: session, projectName: project, rules: groupingRules)?.id == rule.id
        }.count
    }

    func toggleGroup(_ name: String) {
        if collapsedGroups.contains(name) {
            collapsedGroups.remove(name)
        } else {
            collapsedGroups.insert(name)
        }
    }

    func saveNotes() {
        guard let selectedSessionId else { return }
        notesStore.save(sessionId: selectedSessionId, text: notesText)
    }

    func loadNotes() {
        notesText = selectedSessionId.map { notesStore.load(sessionId: $0) } ?? ""
    }

    private func restoreGrouping() {
        let snapshot = groupingStore.load()
        groupingMode = snapshot.mode
        groupingRules = snapshot.rules
        unmatchedPlacement = snapshot.unmatched
        rebuildSidebar()
    }

    func updateEffort(_ value: String) {
        effort = value
        updateSelected { $0.effort = value }
    }

    func updatePermissionMode(_ value: String) {
        permissionMode = value
        updateSelected { $0.permissionMode = value }
    }

    func sendDraft() async {
        if slashPaletteVisible {
            applySlashSelection()
            return
        }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        persistSelectedDraft()
        if let command = BangCommand.command(from: text) {
            await runBang(command, chatId: currentChatId())
            return
        }
        await send(text, chatId: currentChatId())
    }

    func interruptLive() async {
        await interruptWorkingSessions()
    }

    func interruptWorkingSessions() async {
        guard let client else { return }
        for (chatId, chat) in chats where chat.status == .working || chat.status == .waiting {
            if let key = chat.sessionKey {
                try? await client.interrupt(sessionKey: key)
            }
            updateChat(chatId) {
                $0.status = .idle
                $0.clearPermissions()
            }
        }
        publishSelection()
    }

    func continueHere() async {
        guard let sessionId = selectedSessionId else { return }
        do {
            try await resume(chatId: sessionId, sessionId: sessionId, prompt: nil, fork: false)
            updateChat(sessionId) { $0.awaitingContinue = false }
            previouslyExternalIds.remove(sessionId)
            publishSelection()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func workInCopy() async {
        guard let sessionId = selectedSessionId else { return }
        do {
            try await resume(chatId: sessionId, sessionId: sessionId, prompt: nil, fork: true)
            publishSelection()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func continueInTerminal(paneId: UUID) async {
        focusPane(paneId)
        guard let cliPath else {
            errorMessage = "Claude CLI was not found."
            return
        }
        guard let chatId = paneChatId(paneId) else { return }
        let chat = chats[chatId]
        let session = sessions.first { $0.sessionId == chatId }
        guard let sessionId = TerminalHandoff.sessionId(chatId: chatId, sessionId: chat?.sessionId ?? session?.sessionId) else {
            errorMessage = "Send a message first so this chat has a session to resume."
            return
        }
        let cwd = chat?.cwd.path ?? session?.cwd ?? selectedFolder?.path
        guard let cwd else { return }
        if session?.isExternal == true {
            do {
                try await SystemTerminal.activate()
            } catch {
                errorMessage = error.localizedDescription
            }
            return
        }
        do {
            if let key = chat?.sessionKey, let client {
                if chat?.status == .working || chat?.status == .waiting {
                    try await client.interrupt(sessionKey: key)
                }
                try await client.close(sessionKey: key)
                detachLive(chatId: chatId, sessionKey: key)
            }
            ownedSessionIds.remove(sessionId)
            try await waitUntilSessionIsFree(sessionId)
            guard let command = TerminalHandoff.command(cliPath: cliPath, cwd: cwd, sessionId: sessionId) else {
                errorMessage = "This chat cannot be resumed in Terminal."
                return
            }
            try await SystemTerminal.open(command: command)
            await refreshSessions()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func waitUntilSessionIsFree(_ sessionId: String) async throws {
        for _ in 0..<10 {
            let agents = try await agentsClient?.fetch() ?? []
            if SessionResumeGuard.canResume(sessionId: sessionId, agents: agents) {
                return
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw NSError(
            domain: "XCombiner",
            code: 9,
            userInfo: [NSLocalizedDescriptionKey: "This session is still running. Close it, then try Terminal again."]
        )
    }

    func requestModelChange(_ next: String) {
        if ModelSwitchPolicy.needsWarning(chatHasTurns: !messages.isEmpty, currentModel: modelName, nextModel: next) {
            pendingModelName = next
            showModelWarning = true
            return
        }
        applyModel(next)
    }

    func confirmModelChange() async {
        if let pendingModelName {
            applyModel(pendingModelName)
        }
        pendingModelName = nil
        showModelWarning = false
        await restartIdleSelectedSessionForModelChange()
    }

    func requestCompact() {
        showCompactConfirm = true
    }

    func confirmCompact() async {
        showCompactConfirm = false
        await send(CompactPolicy.command, chatId: currentChatId())
    }

    func answerPermission(_ decision: PermissionDecision) async {
        guard let pendingPermission else { return }
        await answerPermission(decision, sessionId: currentChatId(), request: pendingPermission)
    }

    func answerPermission(_ decision: PermissionDecision, sessionId: String?) async {
        guard let sessionId, let request = chats[sessionId]?.pendingPermission else { return }
        await answerPermission(decision, sessionId: sessionId, request: request)
    }

    private func answerPermission(_ decision: PermissionDecision, sessionId: String?, request: PermissionRequest) async {
        if case .alwaysAllow = decision {
            alwaysAllowStore.add(AlwaysAllowPolicy.rules(from: request))
            alwaysAllowRules = alwaysAllowStore.rules()
        }
        await sendPermission(decision, request: request, chatId: sessionId)
    }

    func removeAlwaysAllowRule(_ rule: AlwaysAllowRule) {
        alwaysAllowStore.remove(rule)
        alwaysAllowRules = alwaysAllowStore.rules()
    }

    func addAllowedCommand(_ raw: String) {
        guard let rule = AllowedCommand.rule(from: raw) else { return }
        alwaysAllowStore.add([rule])
        alwaysAllowRules = alwaysAllowStore.rules()
    }

    var allowedCommandRules: [AlwaysAllowRule] {
        alwaysAllowRules.filter(AllowedCommand.isCommandRule)
    }

    var otherAlwaysAllowRules: [AlwaysAllowRule] {
        alwaysAllowRules.filter { !AllowedCommand.isCommandRule($0) }
    }

    @discardableResult
    private func sendPermission(_ decision: PermissionDecision, request: PermissionRequest, chatId: String? = nil) async -> Bool {
        guard let client else { return false }
        do {
            try await client.answerPermission(
                sessionKey: request.sessionKey,
                requestId: request.id,
                decision: decision,
                request: request
            )
            let resolvedChatId = chatId ?? keyToChatId[request.sessionKey]
            if let resolvedChatId {
                updateChat(resolvedChatId) { runtime in
                    runtime.permissionQueue.remove(id: request.id)
                    runtime.showCurrentPermission()
                    if runtime.permissionQueue.isEmpty {
                        runtime.status = .working
                    }
                    runtime.lastActivity = Date()
                }
                await allowQueuedPermissions(chatId: resolvedChatId)
            }
            applyLiveStatuses()
            publishSelection()
            return true
        } catch {
            if let resolvedChatId = chatId ?? keyToChatId[request.sessionKey] {
                updateChat(resolvedChatId) { runtime in
                    runtime.permissionQueue.restoreFront(request)
                    runtime.showCurrentPermission()
                }
                applyLiveStatuses()
                publishSelection()
            }
            errorMessage = "The permission answer could not be sent."
            return false
        }
    }

    private func allowQueuedPermissions(chatId: String) async {
        while let request = chat(chatId)?.permissionQueue.current,
              AlwaysAllowPolicy.allows(request, rules: alwaysAllowStore.rules()) {
            let sent = await sendPermission(.allowOnce, request: request, chatId: chatId)
            if !sent { break }
        }
    }

    func selectNextWaiting() {
        rememberDraft(for: selectedSessionId)
        guard let nextId = NeedsYouNavigation.nextSessionId(after: selectedSessionId, in: sessions),
              let session = sessions.first(where: { $0.sessionId == nextId }) else { return }
        Task { await openSession(session) }
    }

    func requestSearchFocus() {
        leftPanelVisible = true
        focusSearch = true
    }

    private func applyCLIStatus(path: String) async throws {
        let auth = ClaudeAuth(cliPath: path)
        cliVersion = try await Task.detached(priority: .userInitiated) {
            try auth.version()
        }.value
        switch CLIVersionPolicy.evaluate(cliVersion) {
        case .supported:
            cliWarning = nil
        case .warnNewerPatch(let message), .unsupported(let message):
            cliWarning = message
        }
        if case .unsupported = CLIVersionPolicy.evaluate(cliVersion) {
            screen = .install
            errorMessage = cliWarning
            return
        }
        let loggedIn = try await Task.detached(priority: .userInitiated) {
            try auth.isLoggedIn()
        }.value
        if loggedIn {
            screen = folders.isEmpty ? .folder : .workspace
        } else {
            screen = .login
        }
    }

    private func openRestoredWorkspaceIfNeeded() async {
        guard screen == .workspace, let selectedFolder else { return }
        if trustStore.isTrusted(selectedFolder) {
            await openFolder(selectedFolder)
        } else {
            trustFolder = selectedFolder
        }
    }

    func send(_ text: String, chatId: String?, recordUserMessage: Bool = true) async {
        guard let client else { return }
        if recordUserMessage, let command = BangCommand.command(from: text) {
            await runBang(command, chatId: chatId)
            return
        }
        let resolvedId = chatId ?? ensureNewChatId(folder: selectedFolder ?? URL(fileURLWithPath: "/"))
        if ChatSplit.isPlaceholder(resolvedId), let selectedFolder {
            updateChat(resolvedId) { runtime in
                if runtime.sessionId == nil { runtime.cwd = selectedFolder }
            }
        }
        let folder = chat(resolvedId)?.cwd ?? selectedFolder
        guard let folder else { return }
        if !trustStore.isTrusted(folder) {
            trustFolder = folder
            return
        }
        let targetExternal = sessions.first { $0.sessionId == resolvedId }?.isExternal == true
        let targetAwaiting = chat(resolvedId)?.awaitingContinue == true
        guard !targetExternal && !targetAwaiting else {
            errorMessage = "This session is open in Terminal. Close it there to continue here."
            return
        }
        let live = chats[resolvedId]?.isLive == true
        if !live, !ConcurrentSessionQueue.canStart(workingCount: workingSessionCount(), limit: concurrentLimit) {
            queuedSends.append(QueuedPrompt(chatId: resolvedId, text: text))
            queuedCount = queuedSends.count
            errorMessage = "Working session limit reached. This message is queued."
            return
        }
        updateChat(resolvedId) { runtime in
            if recordUserMessage, text != CompactPolicy.command {
                runtime.messages.append(ChatMessage(id: UUID().uuidString, role: "user", text: text, cards: []))
            }
            runtime.lastActivity = Date()
            runtime.status = .working
            runtime.turnStartedAt = Date()
        }
        publishSelection()
        do {
            if let key = chat(resolvedId)?.sessionKey {
                try await client.send(sessionKey: key, text: text)
                return
            }
            if let sessionId = chat(resolvedId)?.sessionId {
                try await resume(chatId: resolvedId, sessionId: sessionId, prompt: text, fork: false)
                return
            }
            try await start(chatId: resolvedId, prompt: text, resume: nil, fork: false)
        } catch {
            updateChat(resolvedId) { $0.status = .idle }
            publishSelection()
            errorMessage = error.localizedDescription
        }
    }

    func start(chatId: String, prompt: String?, resume: String?, fork: Bool) async throws {
        guard let client, let chat = chat(chatId) else { return }
        let key = UUID().uuidString
        updateChat(chatId) { $0.sessionKey = key }
        keyToChatId[key] = chatId
        let stream = try await client.startSession(
            StartSessionRequest(
                sessionKey: key,
                cwd: chat.cwd,
                prompt: prompt ?? "",
                model: chat.modelName,
                effort: chat.effort,
                resumeSessionId: resume,
                fork: fork,
                permissionMode: chat.permissionMode
            )
        )
        eventTasks[key]?.cancel()
        eventTasks[key] = Task { await consume(stream, sessionKey: key) }
    }

    func resume(chatId: String, sessionId: String, prompt: String?, fork: Bool) async throws {
        guard let cliPath else { return }
        if !fork {
            let agents = try await AgentsJSONClient(cliPath: cliPath).fetch()
            guard SessionResumeGuard.canResume(sessionId: sessionId, agents: agents) else {
                throw NSError(
                    domain: "XCombiner",
                    code: 3,
                    userInfo: [NSLocalizedDescriptionKey: "This session is open in Terminal. Close it there to continue here."]
                )
            }
        }
        if fork {
            let copyId = "copy-\(UUID().uuidString)"
            var copy = makeChat(cwd: chat(chatId)?.cwd ?? selectedFolder ?? URL(fileURLWithPath: "/"), sessionId: nil)
            copy.messages = []
            chats[copyId] = copy
            assignChat(copyId, to: focusedPaneId)
            selectedSessionId = copyId
            try await start(chatId: copyId, prompt: prompt, resume: sessionId, fork: true)
            return
        }
        try await start(chatId: chatId, prompt: prompt, resume: sessionId, fork: false)
    }

    private func consume(_ stream: AsyncStream<AgentEvent>, sessionKey: String) async {
        for await event in stream {
            guard let chatId = keyToChatId[sessionKey] else { continue }
            updateChat(chatId) { $0.lastActivity = Date() }
            switch event {
            case .stream(_, let sessionId, let text):
                rememberSessionId(sessionId, chatId: chatId, sessionKey: sessionKey)
                updateChat(chatId) { $0.pendingStream = StreamCoalescer.append(text, onto: $0.pendingStream) }
                scheduleFlush()
            case .toolResults(_, let results):
                updateChat(chatId) { runtime in
                    for result in results { runtime.pendingResults[result.toolUseId] = result }
                    runtime.messages = ToolResultBinder.apply(Array(runtime.pendingResults.values), to: runtime.messages)
                }
                publishSelection()
            case .assistant(_, let sessionId, let text, let cards):
                rememberSessionId(sessionId, chatId: chatId, sessionKey: sessionKey)
                flushChat(chatId)
                updateChat(chatId) { runtime in
                    guard !text.isEmpty || !cards.isEmpty else { return }
                    runtime.messages.append(ChatMessage(id: UUID().uuidString, role: "assistant", text: text, cards: cards))
                    runtime.messages = ToolResultBinder.apply(Array(runtime.pendingResults.values), to: runtime.messages)
                    runtime.liveText = ""
                }
                publishSelection()
            case .permission(let request):
                flushChat(chatId)
                if AlwaysAllowPolicy.allows(request, rules: alwaysAllowStore.rules()) {
                    await sendPermission(.allowOnce, request: request, chatId: chatId)
                    continue
                }
                updateChat(chatId) { runtime in
                    runtime.permissionQueue.enqueue(request)
                    runtime.showCurrentPermission()
                }
                applyLiveStatuses()
                publishSelection()
            case .result(_, let sessionId, let text):
                rememberSessionId(sessionId, chatId: chatId, sessionKey: sessionKey)
                if slashCatalogSessionKey == sessionKey {
                    slashCatalogLoaded = false
                }
                flushChat(chatId)
                updateChat(chatId) { runtime in
                    if runtime.messages.last?.role != "assistant", !text.isEmpty {
                        runtime.messages.append(ChatMessage(id: UUID().uuidString, role: "assistant", text: text, cards: []))
                    }
                    runtime.liveText = ""
                    runtime.status = .idle
                    runtime.turnStartedAt = nil
                    runtime.clearPermissions()
                }
                applyLiveStatuses()
                publishSelection()
                if slashPaletteVisible {
                    Task { await loadSlashCatalog() }
                }
                await refreshSessions()
                await drainQueue()
            case .failed(_, let message):
                errorMessage = message
                detachLive(chatId: chatId, sessionKey: sessionKey)
            case .closed:
                detachLive(chatId: chatId, sessionKey: sessionKey)
            case .started:
                break
            }
        }
    }

    private func rememberSessionId(_ sessionId: String?, chatId: String, sessionKey: String) {
        guard let sessionId else { return }
        ownedSessionIds.insert(sessionId)
        updateChat(chatId) { $0.sessionId = sessionId }
        if chatId != sessionId {
            rekeyChat(from: chatId, to: sessionId, sessionKey: sessionKey)
            Task { await refreshSessions() }
        }
    }

    private func rekeyChat(from oldId: String, to newId: String, sessionKey: String) {
        guard var chat = chats.removeValue(forKey: oldId) else { return }
        chat.sessionId = newId
        chats[newId] = chat
        keyToChatId[sessionKey] = newId
        terminal.rekey(from: oldId, to: newId)
        rekeyPanes(from: oldId, to: newId)
        if selectedSessionId == nil || selectedSessionId == oldId || paneChatId(focusedPaneId) == newId {
            selectedSessionId = newId
            notesStore.move(from: oldId, to: newId)
            if notesText.isEmpty {
                loadNotes()
            } else {
                notesStore.save(sessionId: newId, text: notesText)
            }
        }
        queuedSends = queuedSends.map { item in
            item.chatId == oldId ? QueuedPrompt(chatId: newId, text: item.text) : item
        }
    }

    private func detachLive(chatId: String, sessionKey: String) {
        eventTasks[sessionKey] = nil
        keyToChatId[sessionKey] = nil
        updateChat(chatId) { runtime in
            runtime.sessionKey = nil
            runtime.status = .idle
            runtime.liveText = ""
            runtime.pendingStream = ""
            runtime.clearPermissions()
        }
        applyLiveStatuses()
        publishSelection()
        if slashCatalogSessionKey == sessionKey {
            slashCatalog = .empty
            slashCatalogLoaded = false
            slashCatalogSessionKey = nil
        }
    }

    private func drainQueue() async {
        guard !queuedSends.isEmpty else { return }
        guard ConcurrentSessionQueue.canStart(workingCount: workingSessionCount(), limit: concurrentLimit) else { return }
        let next = queuedSends.removeFirst()
        queuedCount = queuedSends.count
        await send(next.text, chatId: next.chatId)
    }

    private func workingSessionCount() -> Int {
        chats.values.filter { $0.status == .working || $0.status == .waiting }.count
    }

    private func loadLatestHistory(chatId: String, client: any AgentClient) async throws {
        guard var chat = chats[chatId], let sessionId = chat.sessionId else { return }
        let tail = try await client.loadLatestMessages(
            sessionId: sessionId,
            in: chat.cwd,
            limit: HistoryPaging.initialWindowSize
        )
        chat.historyStartOffset = tail.offset
        chat.messages = tail.messages
        chat.canLoadEarlierHistory = tail.offset > 0
        chats[chatId] = chat
        publishSelection()
    }

    private func restartIdleSelectedSessionForModelChange() async {
        guard let chat = selectedChat(), chat.status == .idle, let key = chat.sessionKey, let client else { return }
        try? await client.close(sessionKey: key)
        if let chatId = currentChatId() {
            detachLive(chatId: chatId, sessionKey: key)
        }
    }

    private func startClient(cliPath: String) throws {
        guard let node = NodeLocator().locate() else {
            throw NSError(domain: "XCombiner", code: 4, userInfo: [NSLocalizedDescriptionKey: "Node.js is required to run the Claude helper."])
        }
        let helperRoot = Bundle.main.resourceURL?.appendingPathComponent("Helper")
            ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Helper")
        let helper = HelperProcess(nodePath: node, helperRoot: helperRoot)
        client = SDKAgentClient(helper: helper, cliPath: cliPath)
        agentsClient = AgentsJSONClient(cliPath: cliPath)
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.pollExternalSessions()
                let active = NSApp.isActive
                try? await Task.sleep(for: .seconds(active ? 3 : 10))
            }
        }
        idleTask?.cancel()
        idleTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.closeIdleIfNeeded()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private func pollExternalSessions() async {
        guard screen == .workspace else { return }
        do {
            let agents = try await agentsClient?.fetch() ?? []
            let next = sessions.map { markExternal($0, agents: agents) }
            if next != sessions {
                sessions = next
            }
            applyLiveStatuses()
            rememberExternalClosures()
            rebuildSidebar()
        } catch {
            errorMessage = "External sessions could not be checked."
        }
    }

    private func closeIdleIfNeeded() async {
        guard let client else { return }
        for (chatId, chat) in chats {
            guard let key = chat.sessionKey else { continue }
            if IdleTimeoutPolicy.shouldClose(
                lastActivity: chat.lastActivity,
                now: Date(),
                timeoutMinutes: idleTimeoutMinutes,
                status: chat.status
            ) {
                try? await client.close(sessionKey: key)
                detachLive(chatId: chatId, sessionKey: key)
            }
        }
    }

    private func markExternal(_ session: SessionSummary, agents: [ExternalAgent]) -> SessionSummary {
        var copy = session
        if let agent = agents.first(where: { $0.sessionId == session.sessionId }), !ownedSessionIds.contains(session.sessionId) {
            copy.isExternal = true
            copy.status = agent.status == "waiting" ? .waiting : .working
            copy.waitingFor = agent.waitingFor
        } else if copy.isExternal {
            copy.isExternal = false
            copy.status = .idle
            copy.waitingFor = nil
        }
        return copy
    }

    private func applyLiveStatuses() {
        let next = sessions.map { session in
            guard let chat = chats[session.sessionId], !session.isExternal else { return session }
            var copy = session
            copy.status = chat.status
            copy.waitingFor = chat.waitingFor ?? session.waitingFor
            return copy
        }
        if next != sessions {
            sessions = next
        }
        rebuildSidebar()
    }

    private func rememberExternalClosures() {
        let externalIds = Set(sessions.filter(\.isExternal).map(\.sessionId))
        previouslyExternalIds.formUnion(externalIds)
        for pane in panes {
            let chatId = pane.chatId
            if previouslyExternalIds.contains(chatId), !externalIds.contains(chatId), chats[chatId]?.isLive != true {
                updateChat(chatId) { $0.awaitingContinue = true }
            }
            if sessions.first(where: { $0.sessionId == chatId })?.isExternal == true {
                updateChat(chatId) { $0.awaitingContinue = false }
            }
        }
        publishSelection()
        publishActionNotifications()
    }

    func setTranscriptStyle(_ style: TranscriptStyle) {
        transcriptStyle = style
        UserDefaults.standard.set(style.rawValue, forKey: "transcriptStyle")
    }

    func toggleExpandedGroup(_ id: String) {
        toggleExpanded(\.expandedGroups, id: id)
    }

    func toggleExpandedCall(_ id: String) {
        toggleExpanded(\.expandedCalls, id: id)
    }

    func toggleExpandedPaste(_ id: String) {
        toggleExpanded(\.expandedPastes, id: id)
    }

    private func toggleExpanded(_ keyPath: WritableKeyPath<ChatRuntime, Set<String>>, id: String) {
        updateSelected { chat in
            if chat[keyPath: keyPath].contains(id) {
                chat[keyPath: keyPath].remove(id)
            } else {
                chat[keyPath: keyPath].insert(id)
            }
        }
        publishSelection()
    }

    private func restoreTranscriptStyle() {
        guard let raw = UserDefaults.standard.string(forKey: "transcriptStyle"),
              let style = TranscriptStyle(rawValue: raw) else { return }
        transcriptStyle = style
    }

    private func restoreRightPanelWidth() {
        let stored = UserDefaults.standard.double(forKey: "rightPanelWidth")
        if stored > 0 {
            rightPanelWidth = RightPanelLayout.clamped(CGFloat(stored), available: 1600, leftWidth: 288)
        }
    }

    private func restoreSplitRatio() {
        let stored = UserDefaults.standard.double(forKey: "chatSplitRatio")
        if stored > 0 {
            splitRatio = ChatSplit.clampedRatio(CGFloat(stored))
        }
    }

    private func restoreActionNotifications() {
        if UserDefaults.standard.object(forKey: "actionNotificationsEnabled") != nil {
            actionNotificationsEnabled = UserDefaults.standard.bool(forKey: "actionNotificationsEnabled")
        }
    }

    private func publishActionNotifications() {
        let awaiting = Set(chats.compactMap { id, chat in chat.awaitingContinue ? id : nil })
        actionNotifier.sync(
            items: ActionNotificationPolicy.items(
                sessions: sessions,
                awaitingContinueIds: awaiting,
                liveWaiting: liveNotificationItems()
            ),
            enabled: actionNotificationsEnabled,
            selectedSessionId: selectedSessionId,
            visibleSessionIds: visibleSessionIds
        )
    }

    private func liveNotificationItems() -> [ActionNotificationItem] {
        chats.compactMap { id, chat in
            guard chat.status == .waiting, let permission = chat.pendingPermission else { return nil }
            let title = sessions.first { $0.sessionId == id }?.title ?? "New chat"
            return ActionNotificationItem(
                sessionId: id,
                title: title,
                reason: chat.waitingFor ?? "permission",
                requestId: permission.id,
                detail: permission.detail,
                toolName: permission.toolName
            )
        }
    }

    private func persistFolders() {
        UserDefaults.standard.set(folders.map(\.path), forKey: folderDefaultsKey)
    }

    private func restoreFolders() {
        let paths = UserDefaults.standard.stringArray(forKey: folderDefaultsKey) ?? []
        folders = paths.map { URL(fileURLWithPath: $0) }
        selectedFolder = folders.first
        rebuildSidebar()
    }

    func makeChat(cwd: URL, sessionId: String?) -> ChatRuntime {
        ChatRuntime(
            sessionId: sessionId,
            cwd: cwd,
            modelName: modelName,
            effort: effort,
            permissionMode: permissionMode
        )
    }

    func currentChatId() -> String? {
        paneChatId(focusedPaneId)
    }

    func ensureNewChatId(folder: URL) -> String {
        let chatId = paneChatId(focusedPaneId) ?? ChatSplit.newChatId()
        if chats[chatId] == nil {
            chats[chatId] = makeChat(cwd: folder, sessionId: nil)
            assignChat(chatId, to: focusedPaneId)
        } else if ChatSplit.isPlaceholder(chatId) {
            updateChat(chatId) { $0.cwd = folder }
        }
        return chatId
    }

    func selectedChat() -> ChatRuntime? {
        currentChatId().flatMap { chats[$0] }
    }

    func paneChatId(_ paneId: UUID) -> String? {
        panes.first { $0.id == paneId }?.chatId
    }

    func chat(_ chatId: String) -> ChatRuntime? {
        chats[chatId]
    }

    func updateChat(_ chatId: String, mutate: (inout ChatRuntime) -> Void) {
        guard var chat = chats[chatId] else { return }
        mutate(&chat)
        chats[chatId] = chat
    }

    func updateSelected(mutate: (inout ChatRuntime) -> Void) {
        guard let chatId = currentChatId() else { return }
        if chats[chatId] == nil {
            chats[chatId] = makeChat(cwd: selectedFolder ?? URL(fileURLWithPath: "/"), sessionId: nil)
        }
        updateChat(chatId, mutate: mutate)
    }

    func persistSelectedDraft() {
        updateSelected { $0.draft = draft }
    }

    private func applyModel(_ next: String) {
        modelName = next
        updateSelected { $0.modelName = next }
    }

    func publishSelection() {
        let chat = selectedChat()
        let nextMessages = ToolResultBinder.bind(chat?.messages ?? [])
        if nextMessages != messages { messages = nextMessages }
        let nextVisible = TranscriptFilter.visibleMessages(from: messages)
        if nextVisible != visibleMessages { visibleMessages = nextVisible }
        let nextLive = chat?.liveText ?? ""
        if nextLive != liveText { liveText = nextLive }
        pendingPermission = chat?.pendingPermission
        pendingQuestions = chat?.pendingQuestions ?? []
        pendingPlan = chat?.pendingPlan
        canLoadEarlierHistory = chat?.canLoadEarlierHistory ?? false
        isWorking = chat?.isWorking ?? false
        turnStartedAt = chat?.turnStartedAt
        expandedGroups = chat?.expandedGroups ?? []
        expandedCalls = chat?.expandedCalls ?? []
        expandedPastes = chat?.expandedPastes ?? []
        transcriptProjectPath = chat?.cwd.path ?? selectedFolder?.path ?? ""
        awaitingContinue = chat?.awaitingContinue ?? false
        let nextDraft = chat?.draft ?? draft
        if nextDraft != draft {
            slashPaletteDismissed = false
            draft = nextDraft
        }
        if let chat {
            modelName = chat.modelName
            effort = chat.effort
            permissionMode = chat.permissionMode
        }
        syncTerminalSession()
    }

    private func scheduleFlush() {
        guard flushTask == nil else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: StreamCoalescer.flushIntervalNanoseconds)
            await self?.flushAll()
        }
    }

    private func flushAll() async {
        flushTask = nil
        for chatId in Array(chats.keys) {
            flushChat(chatId)
        }
        publishSelection()
    }

    private func flushChat(_ chatId: String) {
        updateChat(chatId) { runtime in
            let flushed = StreamCoalescer.flush(liveText: runtime.liveText, pending: runtime.pendingStream)
            runtime.liveText = flushed.liveText
            runtime.pendingStream = flushed.pending
        }
    }
}
