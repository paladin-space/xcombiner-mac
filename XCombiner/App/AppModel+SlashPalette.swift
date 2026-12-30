import Foundation

extension AppModel {
    var slashQuery: String {
        SlashPalette.query(from: draft)
    }

    var slashCommands: [CatalogCommand] {
        SlashPalette.commands(in: slashCatalog, query: slashQuery)
    }

    var slashTools: [CatalogTool] {
        SlashPalette.tools(in: slashCatalog, query: slashQuery)
    }

    var slashPlugins: [CatalogPlugin] {
        SlashPalette.plugins(in: slashCatalog, query: slashQuery)
    }

    var slashPluginServers: [CatalogMCPServer] {
        SlashPalette.pluginServers(in: slashCatalog, query: slashQuery)
    }

    func dismissSlashPalette() {
        slashPaletteDismissed = true
        slashPaletteVisible = false
    }

    func selectSlashTab(_ tab: SlashPaletteTab) {
        slashPaletteTab = tab
        slashSelection = 0
    }

    func moveSlashSelection(_ delta: Int) {
        let count = SlashPalette.itemCount(tab: slashPaletteTab, catalog: slashCatalog, query: slashQuery)
        slashSelection = SlashPalette.movedSelection(slashSelection, delta: delta, count: count)
    }

    func applySlashSelection() {
        guard slashPaletteTab == .commands, slashCommands.indices.contains(slashSelection) else { return }
        insertSlashCommand(slashCommands[slashSelection])
    }

    func chooseSlashCommand(_ command: CatalogCommand) {
        insertSlashCommand(command)
    }

    private func insertSlashCommand(_ command: CatalogCommand) {
        draft = SlashPalette.insertedDraft(for: command)
        slashPaletteVisible = false
    }

    func syncSlashPalette() {
        if SlashPalette.isTypingCommand(draft) {
            guard !slashPaletteDismissed else {
                slashPaletteVisible = false
                return
            }
            slashPaletteVisible = true
            slashSelection = 0
            Task { await loadSlashCatalog() }
            return
        }
        slashPaletteVisible = false
        slashPaletteDismissed = false
    }

    func loadSlashCatalog() async {
        guard canSend, let client, !slashCatalogTaskRunning else { return }
        if slashCatalogLoaded,
           slashCatalogError == nil,
           let key = selectedChat()?.sessionKey,
           slashCatalogSessionKey == key {
            return
        }
        slashCatalogTaskRunning = true
        slashCatalogLoading = true
        defer {
            slashCatalogTaskRunning = false
            slashCatalogLoading = false
        }
        do {
            let key = try await ensureCatalogSession()
            if slashCatalogSessionKey == key, slashCatalogLoaded, slashCatalogError == nil {
                return
            }
            slashCatalog = try await client.capabilities(sessionKey: key)
            slashCatalogSessionKey = key
            slashCatalogLoaded = true
            slashCatalogError = nil
            clampSlashSelection()
        } catch {
            slashCatalogError = error.localizedDescription
        }
    }

    private func ensureCatalogSession() async throws -> String {
        let folder = selectedFolder ?? folders.first ?? URL(fileURLWithPath: "/")
        let chatId = currentChatId() ?? ensureNewChatId(folder: folder)
        guard let chat = chat(chatId) else {
            throw catalogError("This chat is not ready.")
        }
        if !trustStore.isTrusted(chat.cwd) {
            trustFolder = chat.cwd
            throw catalogError("Trust this folder to load commands.")
        }
        if let key = chat.sessionKey { return key }
        if let sessionId = chat.sessionId {
            try await resume(chatId: chatId, sessionId: sessionId, prompt: nil, fork: false)
        } else {
            try await start(chatId: chatId, prompt: nil, resume: nil, fork: false)
        }
        guard let key = self.chat(chatId)?.sessionKey ?? selectedChat()?.sessionKey else {
            throw catalogError("The session did not start.")
        }
        return key
    }

    private func clampSlashSelection() {
        let count = SlashPalette.itemCount(tab: slashPaletteTab, catalog: slashCatalog, query: slashQuery)
        if slashSelection >= count { slashSelection = max(0, count - 1) }
    }

    private func catalogError(_ message: String) -> NSError {
        NSError(domain: "XCombiner", code: 5, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
