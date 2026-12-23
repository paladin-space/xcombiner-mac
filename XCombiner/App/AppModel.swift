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
    var showSettings = false

    private var client: (any AgentClient)?
    private var agentsClient: AgentsJSONClient?
    private var liveKey: String?
    private var liveSessionId: String?
    private var pollTask: Task<Void, Never>?
    private var idleTask: Task<Void, Never>?
    private var lastActivity = Date()
    private let trustStore = FolderTrustStore()
    private var eventTask: Task<Void, Never>?

    func bootstrap() async {
        userName = NSFullUserName()
        guard let path = CLILocator().locate() else {
            screen = .install
            return
        }
        cliPath = path
        do {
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
            try startClient(cliPath: path)
            startPolling()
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
        guard let client, let selectedFolder else { return }
        do {
            var listed = try await client.listSessions(in: selectedFolder, limit: 50, offset: 0)
            let agents = try agentsClient?.fetch() ?? []
            listed = listed.map { session in
                var copy = session
                if let agent = agents.first(where: { $0.sessionId == session.sessionId }) {
                    copy.isExternal = true
                    copy.status = agent.status == "waiting" ? .waiting : .working
                    copy.waitingFor = agent.waitingFor
                }
                return copy
            }
            sessions = listed
        } catch {
            errorMessage = "Past chats could not be loaded."
        }
    }

    func openSession(_ session: SessionSummary) async {
        selectedSessionId = session.sessionId
        liveSessionId = session.sessionId
        messages = []
        liveText = ""
        guard let client, let selectedFolder else { return }
        do {
            messages = try await client.loadMessages(sessionId: session.sessionId, in: selectedFolder, limit: 40, offset: 0)
        } catch {
            errorMessage = "This chat could not be opened."
        }
    }

    func startNewChat() {
        selectedSessionId = nil
        liveSessionId = nil
        messages = []
        liveText = ""
        draft = ""
    }

    func sendDraft() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let selectedFolder, let client else { return }
        if !trustStore.isTrusted(selectedFolder) {
            trustFolder = selectedFolder
            return
        }
        draft = ""
        messages.append(ChatMessage(id: UUID().uuidString, role: "user", text: text, cards: []))
        lastActivity = Date()
        do {
            if let liveKey {
                try await client.send(sessionKey: liveKey, text: text)
                return
            }
            if let liveSessionId {
                try await resume(sessionId: liveSessionId, prompt: text)
                return
            }
            try await start(prompt: text, resume: nil)
        } catch {
            errorMessage = error.localizedDescription
        }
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
        } catch {
            errorMessage = "The permission answer could not be sent."
        }
    }

    private func start(prompt: String, resume: String?) async throws {
        guard let client, let selectedFolder else { return }
        let key = UUID().uuidString
        liveKey = key
        let stream = try await client.startSession(
            StartSessionRequest(
                sessionKey: key,
                cwd: selectedFolder,
                prompt: prompt,
                model: modelName,
                effort: effort,
                resumeSessionId: resume,
                fork: false
            )
        )
        eventTask?.cancel()
        eventTask = Task { await consume(stream) }
    }

    private func resume(sessionId: String, prompt: String) async throws {
        guard let cliPath else { return }
        let agents = try AgentsJSONClient(cliPath: cliPath).fetch()
        guard SessionResumeGuard.canResume(sessionId: sessionId, agents: agents) else {
            throw NSError(domain: "XCombiner", code: 3, userInfo: [NSLocalizedDescriptionKey: "This session is open in Terminal. Close it there to continue here."])
        }
        try await start(prompt: prompt, resume: sessionId)
    }

    private func consume(_ stream: AsyncStream<AgentEvent>) async {
        for await event in stream {
            lastActivity = Date()
            switch event {
            case .stream(_, let sessionId, let text):
                liveSessionId = sessionId ?? liveSessionId
                liveText += text
            case .assistant(_, let sessionId, let text, let cards):
                liveSessionId = sessionId ?? liveSessionId
                if !text.isEmpty || !cards.isEmpty {
                    messages.append(ChatMessage(id: UUID().uuidString, role: "assistant", text: text, cards: cards))
                    liveText = ""
                }
            case .permission(let request):
                pendingPermission = request
                pendingQuestions = Self.questions(from: request)
                pendingPlan = Self.plan(from: request)
            case .result(_, let sessionId, let text):
                liveSessionId = sessionId ?? liveSessionId
                if messages.last?.role != "assistant", !text.isEmpty {
                    messages.append(ChatMessage(id: UUID().uuidString, role: "assistant", text: text, cards: []))
                }
                liveText = ""
                await refreshSessions()
            case .failed(_, let message):
                errorMessage = message
                liveKey = nil
            case .closed:
                liveKey = nil
            case .started:
                break
            }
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
            let agents = try agentsClient?.fetch() ?? []
            sessions = sessions.map { session in
                var copy = session
                if let agent = agents.first(where: { $0.sessionId == session.sessionId }) {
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
        } catch {
            errorMessage = "External sessions could not be checked."
        }
    }

    private func closeIdleIfNeeded() async {
        guard let liveKey, let client else { return }
        if IdleTimeoutPolicy.shouldClose(lastActivity: lastActivity, now: Date(), timeoutMinutes: idleTimeoutMinutes, status: .idle) {
            try? await client.close(sessionKey: liveKey)
            self.liveKey = nil
        }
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
