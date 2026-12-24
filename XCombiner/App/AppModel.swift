import AppKit
import Foundation
import Observation

enum AppScreen: Equatable {
    case install
    case login
    case folder
    case workspace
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
    var selectedSessionId: String?
    var messages: [ChatMessage] = []
    var draft: String = ""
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
    var effort = "low"
    var permissionMode = "default"
    var showSettings = false
    var showModelWarning = false
    var pendingModelName: String?
    var showCompactConfirm = false
    var canLoadEarlierHistory = false
    var isWorking = false
    var awaitingContinue = false
    var queuedCount = 0

    private var client: (any AgentClient)?
    private var agentsClient: AgentsJSONClient?
    private var liveKey: String?
    private var liveSessionId: String?
    private var pollTask: Task<Void, Never>?
    private var idleTask: Task<Void, Never>?
    private var lastActivity = Date()
    private var liveStatus: SessionStatus = .idle
    private var historyStartOffset = 0
    private var queuedSends: [String] = []
    private var previouslyExternalIds: Set<String> = []
    private var ownedSessionIds: Set<String> = []
    private let trustStore = FolderTrustStore()
    private var eventTask: Task<Void, Never>?
    private let folderDefaultsKey = "workingFolderPaths"

    var currentSessionIsExternal: Bool {
        sessions.first { $0.sessionId == selectedSessionId }?.isExternal == true
    }

    var canSend: Bool {
        !currentSessionIsExternal && !awaitingContinue
    }

    func bootstrap() async {
        userName = NSFullUserName()
        restoreFolders()
        guard let path = CLILocator().locate() else {
            screen = .install
            return
        }
        cliPath = path
        do {
            try applyCLIStatus(path: path)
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
    }

    func refreshSessions() async {
        guard let client else { return }
        do {
            let agents = try agentsClient?.fetch() ?? []
            var combined: [SessionSummary] = []
            for folder in folders where trustStore.isTrusted(folder) {
                let listed = try await client.listSessions(in: folder, limit: 50, offset: 0)
                combined.append(contentsOf: listed.map { markExternal($0, agents: agents) })
            }
            sessions = combined.sorted { $0.lastModified > $1.lastModified }
            rememberExternalClosures()
        } catch {
            errorMessage = "Past chats could not be loaded."
        }
    }

    func sessions(in folder: URL) -> [SessionSummary] {
        sessions.filter { $0.cwd == folder.path }
    }

    func shouldReloadHistory(for sessionId: String) -> Bool {
        !(liveKey != nil && (liveSessionId == sessionId || liveSessionId == nil))
    }

    func openSession(_ session: SessionSummary) async {
        selectedSessionId = session.sessionId
        if liveKey == nil {
            liveSessionId = session.sessionId
        }
        selectedFolder = folders.first { $0.path == session.cwd } ?? selectedFolder
        messages = []
        liveText = ""
        historyStartOffset = 0
        canLoadEarlierHistory = false
        awaitingContinue = !session.isExternal && previouslyExternalIds.contains(session.sessionId)
        pendingPermission = nil
        pendingQuestions = []
        pendingPlan = nil
        guard let client else { return }
        do {
            try await loadLatestHistory(sessionId: session.sessionId, directory: URL(fileURLWithPath: session.cwd), client: client)
        } catch {
            errorMessage = "This chat could not be opened."
        }
    }

    func loadEarlierHistory() async {
        guard canLoadEarlierHistory, let sessionId = selectedSessionId, let client else { return }
        let directory = selectedFolder ?? URL(fileURLWithPath: sessions.first { $0.sessionId == sessionId }?.cwd ?? "")
        let offset = HistoryPaging.earlierOffset(currentStart: historyStartOffset)
        do {
            let page = try await client.loadMessages(
                sessionId: sessionId,
                in: directory,
                limit: historyStartOffset - offset,
                offset: offset
            )
            messages.insert(contentsOf: page, at: 0)
            historyStartOffset = offset
            canLoadEarlierHistory = historyStartOffset > 0
        } catch {
            errorMessage = "Earlier messages could not be loaded."
        }
    }

    func startNewChat() {
        if liveStatus == .idle, let liveKey {
            Task { try? await client?.close(sessionKey: liveKey) }
            self.liveKey = nil
        }
        selectedSessionId = nil
        liveSessionId = nil
        messages = []
        liveText = ""
        draft = ""
        pendingPermission = nil
        pendingQuestions = []
        pendingPlan = nil
        isWorking = false
        awaitingContinue = false
        canLoadEarlierHistory = false
    }

    func sendDraft() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        await send(text)
    }

    func interruptLive() async {
        guard let liveKey, let client else { return }
        try? await client.interrupt(sessionKey: liveKey)
        isWorking = false
        liveStatus = .idle
    }

    func continueHere() async {
        guard let sessionId = selectedSessionId else { return }
        do {
            try await resume(sessionId: sessionId, prompt: nil, fork: false)
            awaitingContinue = false
            previouslyExternalIds.remove(sessionId)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func workInCopy() async {
        guard let sessionId = selectedSessionId else { return }
        messages = []
        liveText = ""
        do {
            try await resume(sessionId: sessionId, prompt: nil, fork: true)
            awaitingContinue = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func requestModelChange(_ next: String) {
        if ModelSwitchPolicy.needsWarning(chatHasTurns: !messages.isEmpty, currentModel: modelName, nextModel: next) {
            pendingModelName = next
            showModelWarning = true
            return
        }
        modelName = next
    }

    func confirmModelChange() async {
        if let pendingModelName {
            modelName = pendingModelName
        }
        pendingModelName = nil
        showModelWarning = false
        await restartIdleLiveSessionForModelChange()
    }

    func requestCompact() {
        showCompactConfirm = true
    }

    func confirmCompact() async {
        showCompactConfirm = false
        await send(CompactPolicy.command)
    }

    func answerPermission(_ decision: PermissionDecision) async {
        guard let pendingPermission, let client else { return }
        do {
            try await client.answerPermission(
                sessionKey: pendingPermission.sessionKey,
                requestId: pendingPermission.id,
                decision: decision,
                request: pendingPermission
            )
            self.pendingPermission = nil
            pendingQuestions = []
            pendingPlan = nil
            liveStatus = .working
            isWorking = true
            lastActivity = Date()
        } catch {
            errorMessage = "The permission answer could not be sent."
        }
    }

    private func applyCLIStatus(path: String) throws {
        let auth = ClaudeAuth(cliPath: path)
        cliVersion = try auth.version()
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
        if try auth.isLoggedIn() {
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

    private func send(_ text: String) async {
        guard let selectedFolder, let client else { return }
        if !trustStore.isTrusted(selectedFolder) {
            trustFolder = selectedFolder
            return
        }
        guard canSend else {
            errorMessage = "This session is open in Terminal. Close it there to continue here."
            return
        }
        if liveKey == nil, !ConcurrentSessionQueue.canStart(workingCount: workingSessionCount(), limit: concurrentLimit) {
            queuedSends.append(text)
            queuedCount = queuedSends.count
            errorMessage = "Working session limit reached. This message is queued."
            return
        }
        if text != CompactPolicy.command {
            messages.append(ChatMessage(id: UUID().uuidString, role: "user", text: text, cards: []))
        }
        lastActivity = Date()
        liveStatus = .working
        isWorking = true
        do {
            if let liveKey {
                try await client.send(sessionKey: liveKey, text: text)
                return
            }
            if let liveSessionId {
                try await resume(sessionId: liveSessionId, prompt: text, fork: false)
                return
            }
            try await start(prompt: text, resume: nil, fork: false)
        } catch {
            isWorking = false
            liveStatus = .idle
            errorMessage = error.localizedDescription
        }
    }

    private func start(prompt: String?, resume: String?, fork: Bool) async throws {
        guard let client, let selectedFolder else { return }
        let key = UUID().uuidString
        liveKey = key
        let stream = try await client.startSession(
            StartSessionRequest(
                sessionKey: key,
                cwd: selectedFolder,
                prompt: prompt ?? "",
                model: modelName,
                effort: effort,
                resumeSessionId: resume,
                fork: fork,
                permissionMode: permissionMode
            )
        )
        eventTask?.cancel()
        eventTask = Task { await consume(stream) }
    }

    private func resume(sessionId: String, prompt: String?, fork: Bool) async throws {
        guard let cliPath else { return }
        if !fork {
            let agents = try AgentsJSONClient(cliPath: cliPath).fetch()
            guard SessionResumeGuard.canResume(sessionId: sessionId, agents: agents) else {
                throw NSError(
                    domain: "XCombiner",
                    code: 3,
                    userInfo: [NSLocalizedDescriptionKey: "This session is open in Terminal. Close it there to continue here."]
                )
            }
        }
        if fork {
            liveSessionId = nil
            selectedSessionId = nil
        }
        try await start(prompt: prompt, resume: sessionId, fork: fork)
    }

    private func consume(_ stream: AsyncStream<AgentEvent>) async {
        for await event in stream {
            lastActivity = Date()
            switch event {
            case .stream(_, let sessionId, let text):
                rememberSessionId(sessionId)
                liveText += text
            case .assistant(_, let sessionId, let text, let cards):
                rememberSessionId(sessionId)
                appendAssistant(text: text, cards: cards)
            case .permission(let request):
                pendingPermission = request
                pendingQuestions = Self.questions(from: request)
                pendingPlan = Self.plan(from: request)
                liveStatus = .waiting
                isWorking = false
            case .result(_, let sessionId, let text):
                rememberSessionId(sessionId)
                finishTurn(text: text)
                await refreshSessions()
                await drainQueue()
            case .failed(_, let message):
                errorMessage = message
                liveKey = nil
                isWorking = false
                liveStatus = .idle
            case .closed:
                liveKey = nil
                isWorking = false
                liveStatus = .idle
            case .started:
                break
            }
        }
    }

    private func rememberSessionId(_ sessionId: String?) {
        liveSessionId = sessionId ?? liveSessionId
        if let liveSessionId {
            ownedSessionIds.insert(liveSessionId)
        }
        if selectedSessionId == nil {
            selectedSessionId = liveSessionId
        }
    }

    private func appendAssistant(text: String, cards: [ChatCard]) {
        guard !text.isEmpty || !cards.isEmpty else { return }
        messages.append(ChatMessage(id: UUID().uuidString, role: "assistant", text: text, cards: cards))
        liveText = ""
    }

    private func finishTurn(text: String) {
        if messages.last?.role != "assistant", !text.isEmpty {
            messages.append(ChatMessage(id: UUID().uuidString, role: "assistant", text: text, cards: []))
        }
        liveText = ""
        liveStatus = .idle
        isWorking = false
    }

    private func drainQueue() async {
        guard !queuedSends.isEmpty else { return }
        let next = queuedSends.removeFirst()
        queuedCount = queuedSends.count
        await send(next)
    }

    private func workingSessionCount() -> Int {
        liveStatus == .working || liveStatus == .waiting ? 1 : 0
    }

    private func loadLatestHistory(sessionId: String, directory: URL, client: any AgentClient) async throws {
        var scanned: [ChatMessage] = []
        var offset = 0
        while !HistoryPaging.reachedScanCap(scannedCount: scanned.count) {
            let page = try await client.loadMessages(
                sessionId: sessionId,
                in: directory,
                limit: HistoryPaging.pageSize,
                offset: offset
            )
            scanned.append(contentsOf: page)
            offset += page.count
            if !HistoryPaging.hasMore(lastPageCount: page.count) { break }
        }
        historyStartOffset = HistoryPaging.windowStart(scannedCount: scanned.count)
        messages = Array(scanned.dropFirst(historyStartOffset))
        canLoadEarlierHistory = historyStartOffset > 0
    }

    private func restartIdleLiveSessionForModelChange() async {
        guard liveStatus == .idle, let liveKey, let client else { return }
        try? await client.close(sessionKey: liveKey)
        self.liveKey = nil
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
            let agents = try agentsClient?.fetch() ?? []
            sessions = sessions.map { markExternal($0, agents: agents) }
            rememberExternalClosures()
        } catch {
            errorMessage = "External sessions could not be checked."
        }
    }

    private func closeIdleIfNeeded() async {
        guard let liveKey, let client else { return }
        if IdleTimeoutPolicy.shouldClose(
            lastActivity: lastActivity,
            now: Date(),
            timeoutMinutes: idleTimeoutMinutes,
            status: liveStatus
        ) {
            try? await client.close(sessionKey: liveKey)
            self.liveKey = nil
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

    private func rememberExternalClosures() {
        let externalIds = Set(sessions.filter(\.isExternal).map(\.sessionId))
        previouslyExternalIds.formUnion(externalIds)
        if let selectedSessionId, previouslyExternalIds.contains(selectedSessionId), !externalIds.contains(selectedSessionId), liveKey == nil {
            awaitingContinue = true
        }
        if currentSessionIsExternal {
            awaitingContinue = false
        }
    }

    private func persistFolders() {
        UserDefaults.standard.set(folders.map(\.path), forKey: folderDefaultsKey)
    }

    private func restoreFolders() {
        let paths = UserDefaults.standard.stringArray(forKey: folderDefaultsKey) ?? []
        folders = paths.map { URL(fileURLWithPath: $0) }
        selectedFolder = folders.first
    }

    private static func questions(from request: PermissionRequest) -> [UserQuestion] {
        guard request.toolName == "AskUserQuestion",
              let data = request.inputJSON.data(using: .utf8),
              let input = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let questions = input["questions"] as? [[String: Any]] else { return [] }
        return questions.map { question in
            let options = (question["options"] as? [[String: Any]] ?? []).map {
                UserQuestionOption(label: $0["label"] as? String ?? "", description: $0["description"] as? String ?? "")
            }
            return UserQuestion(
                question: question["question"] as? String ?? "",
                header: question["header"] as? String ?? "",
                options: options,
                multiSelect: question["multiSelect"] as? Bool ?? false
            )
        }
    }

    private static func plan(from request: PermissionRequest) -> PlanApproval? {
        guard request.toolName == "ExitPlanMode",
              let data = request.inputJSON.data(using: .utf8),
              let input = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return PlanApproval(plan: input["plan"] as? String ?? "Plan is ready.")
    }
}
