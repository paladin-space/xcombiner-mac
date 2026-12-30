import Foundation

actor SDKAgentClient: AgentClient {
    private let helper: HelperProcess
    private let cliPath: String
    private var continuations: [String: AsyncStream<AgentEvent>.Continuation] = [:]
    private var sessionLocks: [String: FileLock] = [:]
    private var sessionIdByKey: [String: String] = [:]

    init(helper: HelperProcess, cliPath: String) {
        self.helper = helper
        self.cliPath = cliPath
    }

    func prepare() async {
        helper.setEventHandler { [weak self] data in
            Task { await self?.handle(data) }
        }
        try? helper.start()
    }

    func listSessions(in directory: URL, limit: Int, offset: Int) async throws -> [SessionSummary] {
        await prepare()
        let response = try await helper.request([
            "type": "listSessions",
            "dir": directory.path,
            "limit": limit,
            "offset": offset,
        ])
        let rows = response["sessions"] as? [[String: Any]] ?? []
        return rows.compactMap(Self.parseSummary)
    }

    func loadMessages(sessionId: String, in directory: URL, limit: Int, offset: Int) async throws -> [ChatMessage] {
        await prepare()
        let response = try await helper.request([
            "type": "getSessionMessages",
            "sessionId": sessionId,
            "dir": directory.path,
            "limit": limit,
            "offset": offset,
        ])
        let rows = response["messages"] as? [[String: Any]] ?? []
        return rows.map(Self.parseMessage)
    }

    func loadLatestMessages(sessionId: String, in directory: URL, limit: Int) async throws -> HistoryTail {
        await prepare()
        let response = try await helper.request([
            "type": "getLatestSessionMessages",
            "sessionId": sessionId,
            "dir": directory.path,
            "limit": limit,
        ])
        let rows = response["messages"] as? [[String: Any]] ?? []
        return HistoryTail(
            messages: rows.map(Self.parseMessage),
            offset: Self.intValue(response["offset"]) ?? 0,
            total: Self.intValue(response["total"]) ?? rows.count
        )
    }

    func startSession(_ request: StartSessionRequest) async throws -> AsyncStream<AgentEvent> {
        await prepare()
        if let resume = request.resumeSessionId, !request.fork {
            try acquireSessionLock(resume)
            sessionIdByKey[request.sessionKey] = resume
        }
        let (stream, continuation) = AsyncStream<AgentEvent>.makeStream()
        continuations[request.sessionKey] = continuation
        var payload: [String: Any] = [
            "type": "start",
            "sessionKey": request.sessionKey,
            "cwd": request.cwd.path,
            "prompt": request.prompt,
            "model": request.model,
            "effort": request.effort,
            "cliPath": cliPath,
            "fork": request.fork,
            "permissionMode": request.permissionMode,
        ]
        if let resume = request.resumeSessionId {
            payload["resume"] = resume
        }
        _ = try await helper.request(payload)
        return stream
    }

    func send(sessionKey: String, text: String) async throws {
        try helper.send(["type": "send", "sessionKey": sessionKey, "text": text])
    }

    func answerPermission(sessionKey: String, requestId: String, decision: PermissionDecision, request: PermissionRequest) async throws {
        try helper.send([
            "type": "permission",
            "sessionKey": sessionKey,
            "requestId": requestId,
            "decision": encode(decision, request: request),
        ])
    }

    func interrupt(sessionKey: String) async throws {
        try helper.send(["type": "interrupt", "sessionKey": sessionKey])
    }

    func close(sessionKey: String) async throws {
        try helper.send(["type": "close", "sessionKey": sessionKey])
        continuations[sessionKey]?.finish()
        continuations[sessionKey] = nil
        if let sessionId = sessionIdByKey.removeValue(forKey: sessionKey) {
            sessionLocks[sessionId] = nil
        }
    }

    func capabilities(sessionKey: String) async throws -> SessionCatalog {
        await prepare()
        let response = try await helper.request([
            "type": "capabilities",
            "sessionKey": sessionKey,
        ])
        return Self.parseCatalog(response)
    }

    func listModels(in directory: URL) async throws -> [CatalogModel] {
        await prepare()
        let response = try await helper.request([
            "type": "listModels",
            "cwd": directory.path,
            "cliPath": cliPath,
        ])
        if (response["type"] as? String) == "error" {
            let message = response["message"] as? String ?? "The model list could not be loaded."
            throw NSError(domain: "XCombiner", code: 7, userInfo: [NSLocalizedDescriptionKey: message])
        }
        return Self.parseModels(response)
    }

    func summarize(prompt: String, systemPrompt: String, cwd: URL, model: String, effort: String) async throws -> String {
        await prepare()
        let response = try await helper.request([
            "type": "summarize",
            "prompt": prompt,
            "systemPrompt": systemPrompt,
            "cwd": cwd.path,
            "model": model,
            "effort": effort,
            "cliPath": cliPath,
        ])
        if (response["type"] as? String) == "error" {
            let message = response["message"] as? String ?? "Notes could not be summarized."
            throw NSError(domain: "XCombiner", code: 5, userInfo: [NSLocalizedDescriptionKey: message])
        }
        let text = (response["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else {
            throw NSError(domain: "XCombiner", code: 6, userInfo: [NSLocalizedDescriptionKey: "The summary agent returned an empty result."])
        }
        return text
    }

    func loadUsage() async throws -> UsageSnapshot {
        await prepare()
        let response = try await helper.request([
            "type": "getUsage",
            "cliPath": cliPath,
        ])
        if (response["type"] as? String) == "error" {
            let message = response["message"] as? String ?? "Usage could not be loaded."
            throw NSError(domain: "XCombiner", code: 8, userInfo: [NSLocalizedDescriptionKey: message])
        }
        return UsageSnapshot.parse(response)
    }

    private func acquireSessionLock(_ sessionId: String) throws {
        guard let fileLock = FileLock(url: AppSupportPaths.sessionLock(sessionId: sessionId)) else {
            throw NSError(domain: "XCombiner", code: 2, userInfo: [NSLocalizedDescriptionKey: "This session is already open in another XCombiner window."])
        }
        sessionLocks[sessionId] = fileLock
    }

    private func handle(_ data: Data) {
        let payload = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let type = payload["type"] as? String ?? ""
        if type == "helperCrashed" {
            let values = Array(continuations.values)
            continuations.removeAll()
            for continuation in values {
                continuation.yield(.failed(sessionKey: nil, message: "The Claude helper stopped. Resume the chat to continue."))
                continuation.finish()
            }
            return
        }
        guard let sessionKey = payload["sessionKey"] as? String else { return }
        if let sessionId = payload["sessionId"] as? String {
            sessionIdByKey[sessionKey] = sessionId
        }
        continuations[sessionKey]?.yield(Self.parseEvent(payload, sessionKey: sessionKey))
    }

    private func encode(_ decision: PermissionDecision, request: PermissionRequest) -> [String: Any] {
        let input = (try? JSONSerialization.jsonObject(with: Data(request.inputJSON.utf8))) as? [String: Any] ?? [:]
        switch decision {
        case .allowOnce:
            return ["behavior": "allow", "updatedInput": input]
        case .alwaysAllow:
            let rules = request.suggestions.map { suggestion -> [String: Any] in
                let parsed = PermissionRuleFormatter.ruleValue(from: suggestion, fallbackTool: request.toolName)
                var rule: [String: Any] = ["toolName": parsed.toolName]
                if let content = parsed.ruleContent {
                    rule["ruleContent"] = content
                }
                return rule
            }
            return [
                "behavior": "allow",
                "updatedInput": input,
                "updatedPermissions": [[
                    "type": "addRules",
                    "rules": rules,
                    "behavior": "allow",
                    "destination": request.suggestions.first?.destination ?? "session",
                ]],
            ]
        case .deny:
            return ["behavior": "deny", "message": "The user denied this action."]
        case .answerQuestions(let answers):
            var updated = input
            updated["answers"] = answers
            return ["behavior": "allow", "updatedInput": updated]
        case .approvePlan:
            return ["behavior": "allow", "updatedInput": input]
        case .keepPlanning(let suggestion):
            let message = suggestion.isEmpty ? "Keep planning." : "Keep planning. Suggested changes: \(suggestion)"
            return ["behavior": "deny", "message": message]
        }
    }

    nonisolated static func parseModels(_ response: [String: Any]) -> [CatalogModel] {
        (response["models"] as? [[String: Any]] ?? []).compactMap { row in
            guard let value = row["value"] as? String, !value.isEmpty else { return nil }
            return CatalogModel(
                value: value,
                resolvedModel: row["resolvedModel"] as? String ?? "",
                displayName: row["displayName"] as? String ?? value,
                description: row["description"] as? String ?? "",
                overflow: row["overflow"] as? Bool ?? false
            )
        }
    }

    nonisolated static func parseCatalog(_ response: [String: Any]) -> SessionCatalog {
        let servers = (response["servers"] as? [[String: Any]] ?? []).map { row -> CatalogMCPServer in
            let name = row["name"] as? String ?? ""
            let tools = (row["tools"] as? [[String: Any]] ?? []).map { tool in
                CatalogTool(
                    name: tool["name"] as? String ?? "",
                    description: tool["description"] as? String ?? "",
                    server: name
                )
            }
            return CatalogMCPServer(
                name: name,
                status: row["status"] as? String ?? "",
                source: row["source"] as? String ?? "",
                tools: tools
            )
        }
        return SessionCatalog(
            commands: (response["commands"] as? [[String: Any]] ?? []).compactMap { row in
                guard let name = row["name"] as? String, !name.isEmpty else { return nil }
                return CatalogCommand(
                    name: name,
                    description: row["description"] as? String ?? "",
                    argumentHint: row["argumentHint"] as? String ?? "",
                    aliases: row["aliases"] as? [String] ?? [],
                    builtin: row["builtin"] as? Bool ?? false
                )
            },
            tools: (response["tools"] as? [[String: Any]] ?? []).compactMap { row in
                guard let name = row["name"] as? String, !name.isEmpty else { return nil }
                return CatalogTool(
                    name: name,
                    description: row["description"] as? String ?? "",
                    server: row["server"] as? String ?? ""
                )
            },
            servers: servers,
            plugins: (response["plugins"] as? [[String: Any]] ?? []).compactMap { row in
                guard let name = row["name"] as? String, !name.isEmpty else { return nil }
                return CatalogPlugin(name: name, version: row["version"] as? String ?? "")
            }
        )
    }

    private static func parseSummary(_ row: [String: Any]) -> SessionSummary? {
        guard let sessionId = row["sessionId"] as? String else { return nil }
        let millis = row["lastModified"] as? Double ?? 0
        return SessionSummary(
            sessionId: sessionId,
            title: row["title"] as? String ?? "Untitled chat",
            cwd: row["cwd"] as? String ?? "",
            gitBranch: row["gitBranch"] as? String,
            lastModified: Date(timeIntervalSince1970: millis / 1000),
            status: .idle,
            isExternal: false,
            waitingFor: nil
        )
    }

    private static func parseMessage(_ row: [String: Any]) -> ChatMessage {
        var cards = (row["cards"] as? [[String: Any]] ?? []).map(Self.parseCard)
        let results = (row["toolResults"] as? [[String: Any]] ?? []).map { result in
            ChatCard(
                kind: .result,
                title: "Result",
                detail: "",
                toolUseId: result["toolUseId"] as? String,
                output: result["output"] as? String ?? "",
                isError: result["isError"] as? Bool ?? false
            )
        }
        cards.append(contentsOf: results)
        return ChatMessage(
            id: row["uuid"] as? String ?? UUID().uuidString,
            role: row["type"] as? String ?? "assistant",
            text: row["text"] as? String ?? "",
            cards: cards,
            timestamp: Self.parseTimestamp(row["timestamp"])
        )
    }

    private static func parseCard(_ card: [String: Any]) -> ChatCard {
        ChatCard(
            kind: ChatCardKind(rawValue: card["kind"] as? String ?? "tool") ?? .tool,
            title: card["title"] as? String ?? "Tool",
            detail: card["detail"] as? String ?? "",
            toolUseId: card["toolUseId"] as? String,
            input: card["input"] as? String ?? "",
            output: card["output"] as? String ?? "",
            isError: card["isError"] as? Bool ?? false,
            filePath: card["filePath"] as? String,
            additions: Self.intValue(card["additions"]),
            deletions: Self.intValue(card["deletions"])
        )
    }

    private static func parseEvent(_ payload: [String: Any], sessionKey: String) -> AgentEvent {
        switch payload["type"] as? String {
        case "started":
            return .started(sessionKey: sessionKey)
        case "stream":
            return .stream(sessionKey: sessionKey, sessionId: payload["sessionId"] as? String, text: payload["text"] as? String ?? "")
        case "assistant":
            let cards = (payload["cards"] as? [[String: Any]] ?? []).map(Self.parseCard)
            var text = payload["text"] as? String ?? ""
            if text.isEmpty, let error = payload["error"] as? String, !error.isEmpty {
                text = error
            }
            return .assistant(sessionKey: sessionKey, sessionId: payload["sessionId"] as? String, text: text, cards: cards)
        case "toolResults":
            let results = (payload["results"] as? [[String: Any]] ?? []).map {
                ToolResult(
                    toolUseId: $0["toolUseId"] as? String ?? "",
                    output: $0["output"] as? String ?? "",
                    isError: $0["isError"] as? Bool ?? false
                )
            }
            return .toolResults(sessionKey: sessionKey, results: results)
        case "permission":
            return .permission(parsePermission(payload, sessionKey: sessionKey))
        case "result":
            return .result(sessionKey: sessionKey, sessionId: payload["sessionId"] as? String, text: payload["text"] as? String ?? "")
        case "sessionClosed":
            return .closed(sessionKey: sessionKey, sessionId: payload["sessionId"] as? String)
        default:
            return .stream(sessionKey: sessionKey, sessionId: payload["sessionId"] as? String, text: "")
        }
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let int = value as? Int { return int }
        return (value as? NSNumber)?.intValue
    }

    private static func parseTimestamp(_ value: Any?) -> Date? {
        if let millis = value as? Double {
            return Date(timeIntervalSince1970: millis / 1000)
        }
        if let iso = value as? String {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
        }
        return nil
    }

    private static func parsePermission(_ payload: [String: Any], sessionKey: String) -> PermissionRequest {
        let toolName = payload["toolName"] as? String ?? "Tool"
        let input = payload["input"] as? [String: Any] ?? [:]
        let suggestions = payload["suggestions"] as? [[String: Any]] ?? []
        let inputJSON = (try? JSONSerialization.data(withJSONObject: input)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let detail = (input["command"] as? String) ?? (input["file_path"] as? String) ?? toolName
        return PermissionRequest(
            id: payload["requestId"] as? String ?? UUID().uuidString,
            sessionKey: sessionKey,
            toolName: toolName,
            detail: detail,
            inputJSON: inputJSON,
            suggestions: PermissionRuleFormatter.describe(toolName: toolName, input: input, suggestions: suggestions)
        )
    }
}
