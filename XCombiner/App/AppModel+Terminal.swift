import Foundation

extension AppModel {
    var canShareTerminal: Bool {
        canSend && terminalOutputReady
    }

    func openTerminal() {
        guard let cwd = terminalFolder() else { return }
        guard trustStore.isTrusted(cwd) else {
            trustFolder = cwd
            return
        }
        rightPanelVisible = true
        rightPanelTab = "Terminal"
        bindTerminalCallbacks()
        terminal.prepare(chatId: terminalChatId(), cwd: cwd)
    }

    func runInTerminal(_ command: String, chatId: String, cwd: URL) {
        guard let injectable = TerminalTranscript.injectableCommand(command) else {
            errorMessage = "This command cannot be typed into the terminal."
            return
        }
        rightPanelVisible = true
        rightPanelTab = "Terminal"
        bindTerminalCallbacks()
        terminal.prepare(chatId: chatId, cwd: cwd)
        terminal.run(injectable)
        terminalOutputReady = true
    }

    func restartTerminal() {
        terminal.restart()
        terminalOutputReady = false
        terminal.focus()
    }

    func requestTerminalShare() {
        let output = TerminalTranscript.clipped(terminal.bufferText())
        guard !output.isEmpty else { return }
        terminalShareDraft = output
        showTerminalShareConfirm = true
    }

    func confirmTerminalShare() async {
        let output = terminalShareDraft
        terminalShareDraft = ""
        guard !output.isEmpty else { return }
        let chatId = currentChatId() ?? ensureNewChatId(folder: selectedFolder ?? URL(fileURLWithPath: "/"))
        appendShellTranscript(
            chatId: chatId,
            text: TerminalTranscript.chatLine(command: terminal.lastCommand, output: output)
        )
        terminalOutputReady = false
        await send(
            TerminalTranscript.followUp(command: terminal.lastCommand, output: output),
            chatId: chatId,
            recordUserMessage: false
        )
    }

    func syncTerminalSession() {
        guard terminal.chatId != nil else { return }
        guard let cwd = terminalFolder() else { return }
        guard trustStore.isTrusted(cwd) else { return }
        let chatId = terminalChatId()
        guard terminal.chatId != chatId || terminal.cwd != cwd else { return }
        terminalOutputReady = false
        terminal.prepare(chatId: chatId, cwd: cwd)
    }

    private func bindTerminalCallbacks() {
        terminal.onOutput = { [weak self] in
            guard let self, !self.terminalOutputReady else { return }
            self.terminalOutputReady = true
        }
    }

    private func terminalFolder() -> URL? {
        selectedChat()?.cwd ?? selectedFolder
    }

    private func terminalChatId() -> String {
        currentChatId() ?? selectedSessionId ?? "new"
    }
}
