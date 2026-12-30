import Foundation

extension AppModel {
    var pendingShellCommands: [String] {
        guard pendingPermission == nil, pendingQuestions.isEmpty, pendingPlan == nil else { return [] }
        guard let last = messages.last(where: { $0.role == "assistant" }) else { return [] }
        return BangCommand.suggestedCommands(in: last.text)
    }

    var isShellDraft: Bool {
        BangCommand.command(from: draft) != nil || draft.trimmingCharacters(in: .whitespacesAndNewlines) == "!"
    }

    func runSuggestedShellCommand(_ command: String) async {
        await runBang(command, chatId: currentChatId())
    }

    func runBang(_ command: String, chatId: String?) async {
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

        if BangCommand.needsTerminal(command) {
            runInTerminal(command, chatId: resolvedId, cwd: folder)
            appendShellTranscript(
                chatId: resolvedId,
                text: BangCommand.transcript(
                    command: command,
                    output: "Running in the Terminal tab. When it finishes, use Add to chat.",
                    exitCode: nil
                )
            )
            return
        }

        appendShellTranscript(chatId: resolvedId, text: "! \(command)")
        updateChat(resolvedId) { $0.status = .working }
        publishSelection()
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try ShellCommandRunner.run(command: command, cwd: folder)
            }.value
            let output = result.timedOut
                ? [result.output, "The command timed out. Run it with ! again or in Terminal."]
                    .filter { !$0.isEmpty }
                    .joined(separator: "\n")
                : result.output
            replaceLastShellTranscript(
                chatId: resolvedId,
                text: BangCommand.transcript(command: command, output: output, exitCode: result.timedOut ? nil : result.status)
            )
            updateChat(resolvedId) { $0.status = .idle }
            publishSelection()
            guard !result.timedOut else { return }
            await send(
                BangCommand.followUpPrompt(command: command, output: output, exitCode: result.status),
                chatId: resolvedId,
                recordUserMessage: false
            )
        } catch {
            updateChat(resolvedId) { $0.status = .idle }
            publishSelection()
            errorMessage = "The shell command could not be run."
        }
    }

    func appendShellTranscript(chatId: String, text: String) {
        updateChat(chatId) { runtime in
            runtime.messages.append(ChatMessage(id: UUID().uuidString, role: "user", text: text, cards: []))
            runtime.lastActivity = Date()
        }
        publishSelection()
    }

    private func replaceLastShellTranscript(chatId: String, text: String) {
        updateChat(chatId) { runtime in
            guard let index = runtime.messages.lastIndex(where: { $0.role == "user" }) else { return }
            runtime.messages[index].text = text
        }
        publishSelection()
    }
}
