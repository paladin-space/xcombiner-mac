import AppKit
import Foundation

extension AppModel {
    func paneViewState(_ paneId: UUID) -> ChatPaneViewState {
        let chatId = paneChatId(paneId) ?? ""
        let chat = chats[chatId]
        let session = sessions.first { $0.sessionId == chatId }
        let messages = ToolResultBinder.bind(chat?.messages ?? [])
        let visibleMessages = TranscriptFilter.visibleMessages(from: messages)
        let liveText = chat?.liveText ?? ""
        let visibleLiveText = TranscriptFilter.visibleText(liveText, role: "assistant")
        let isExternal = session?.isExternal == true
        let awaitingContinue = chat?.awaitingContinue ?? false
        let draft = paneId == focusedPaneId ? self.draft : (chat?.draft ?? "")
        let pendingPermission = chat?.pendingPermission
        let pendingQuestions = chat?.pendingQuestions ?? []
        let pendingPlan = chat?.pendingPlan
        let isNewChatCanvas = visibleMessages.isEmpty
            && visibleLiveText.isEmpty
            && (ChatSplit.isPlaceholder(chatId) || session == nil)
        return ChatPaneViewState(
            paneId: paneId,
            chatId: chatId,
            session: session,
            messages: messages,
            liveText: liveText,
            visibleLiveText: visibleLiveText,
            draft: draft,
            pendingPermission: pendingPermission,
            pendingQuestions: pendingQuestions,
            pendingPlan: pendingPlan,
            canLoadEarlierHistory: chat?.canLoadEarlierHistory ?? false,
            isWorking: chat?.isWorking ?? false,
            awaitingContinue: awaitingContinue,
            isExternal: isExternal,
            canSend: !isExternal && !awaitingContinue,
            canOpenInTerminal: TerminalHandoff.sessionId(chatId: chatId, sessionId: chat?.sessionId ?? session?.sessionId) != nil,
            isNewChatCanvas: isNewChatCanvas,
            turnStartedAt: chat?.turnStartedAt,
            expandedGroups: chat?.expandedGroups ?? [],
            expandedCalls: chat?.expandedCalls ?? [],
            expandedPastes: chat?.expandedPastes ?? [],
            transcriptProjectPath: chat?.cwd.path ?? selectedFolder?.path ?? "",
            modelName: chat?.modelName ?? modelName,
            permissionMode: chat?.permissionMode ?? permissionMode,
            pendingShellCommands: pendingShellCommands(for: chat),
            isShellDraft: BangCommand.command(from: draft) != nil || draft.trimmingCharacters(in: .whitespacesAndNewlines) == "!",
            queuedCount: paneId == focusedPaneId ? queuedCount : 0
        )
    }

    func focusPane(_ paneId: UUID) {
        guard panes.contains(where: { $0.id == paneId }), focusedPaneId != paneId else { return }
        persistSelectedDraft()
        saveNotes()
        focusedPaneId = paneId
        syncSelectedSessionFromFocus()
        publishSelection()
        loadNotes()
        publishSidebar()
    }

    func splitChat() {
        guard ChatSplitLayout.canSplit(panes) else { return }
        persistSelectedDraft()
        saveNotes()
        let chatId = ChatSplit.newChatId()
        chats[chatId] = makeChat(cwd: selectedFolder ?? folders.first ?? URL(fileURLWithPath: "/"), sessionId: nil)
        let pane = ChatPane(id: UUID(), chatId: chatId)
        panes.append(pane)
        focusedPaneId = pane.id
        selectedSessionId = nil
        draft = ""
        notesText = ""
        publishSelection()
        publishSidebar()
    }

    func closePane(_ paneId: UUID) {
        guard let result = ChatSplitLayout.closing(paneId: paneId, panes: panes, focusedPaneId: focusedPaneId) else { return }
        persistSelectedDraft()
        saveNotes()
        panes = result.panes
        focusedPaneId = result.focusedPaneId
        pruneUnusedPlaceholderChats()
        syncSelectedSessionFromFocus()
        publishSelection()
        loadNotes()
        publishSidebar()
    }

    func toggleSplit() {
        if isSplit {
            if let secondary = panes.last, secondary.id != panes.first?.id {
                closePane(secondary.id)
            }
        } else {
            splitChat()
        }
    }

    func setDraft(_ text: String, paneId: UUID) {
        if focusedPaneId != paneId {
            focusPane(paneId)
        }
        draft = text
    }

    func sendDraft(paneId: UUID) async {
        focusPane(paneId)
        await sendDraft()
    }

    func insertDroppedFiles(_ urls: [URL], paneId: UUID) {
        guard paneViewState(paneId).canSend else {
            errorMessage = "This chat cannot take files right now."
            return
        }
        focusPane(paneId)
        let projectPath = paneViewState(paneId).transcriptProjectPath
        let mentions = urls.prefix(DroppedFiles.maxCount).compactMap { url -> String? in
            let file = url.standardizedFileURL
            guard file.isFileURL, FileManager.default.fileExists(atPath: file.path) else { return nil }
            return DroppedFiles.mention(for: file, projectPath: projectPath)
        }
        guard !mentions.isEmpty else {
            errorMessage = "Those files could not be added."
            return
        }
        draft = DroppedFiles.insert(Array(mentions), into: draft)
    }

    func insertPasteboardFiles(paneId: UUID) -> Bool {
        let urls = DroppedFileLoader.urls(from: .general)
        guard !urls.isEmpty else { return false }
        insertDroppedFiles(urls, paneId: paneId)
        return true
    }

    func resizeSplit(to ratio: CGFloat) {
        splitRatio = ChatSplit.clampedRatio(ratio)
        UserDefaults.standard.set(Double(splitRatio), forKey: "chatSplitRatio")
    }

    func toggleExpandedGroup(_ id: String, paneId: UUID) {
        toggleExpanded(\.expandedGroups, id: id, paneId: paneId)
    }

    func toggleExpandedCall(_ id: String, paneId: UUID) {
        toggleExpanded(\.expandedCalls, id: id, paneId: paneId)
    }

    func toggleExpandedPaste(_ id: String, paneId: UUID) {
        toggleExpanded(\.expandedPastes, id: id, paneId: paneId)
    }

    func assignChat(_ chatId: String, to paneId: UUID) {
        guard let index = panes.firstIndex(where: { $0.id == paneId }) else { return }
        panes[index].chatId = chatId
    }

    func rekeyPanes(from oldId: String, to newId: String) {
        for index in panes.indices where panes[index].chatId == oldId {
            panes[index].chatId = newId
        }
    }

    func pruneUnusedPlaceholderChats() {
        let visible = Set(panes.map(\.chatId))
        chats = chats.filter { id, chat in
            if visible.contains(id) { return true }
            if chat.isLive || !chat.messages.isEmpty { return true }
            return !ChatSplit.isPlaceholder(id)
        }
    }

    func syncSelectedSessionFromFocus() {
        guard let chatId = paneChatId(focusedPaneId) else {
            selectedSessionId = nil
            return
        }
        if let sessionId = chats[chatId]?.sessionId {
            selectedSessionId = sessionId
            return
        }
        selectedSessionId = ChatSplit.isPlaceholder(chatId) ? nil : chatId
    }

    private func pendingShellCommands(for chat: ChatRuntime?) -> [String] {
        guard let chat else { return [] }
        guard chat.pendingPermission == nil, chat.pendingQuestions.isEmpty, chat.pendingPlan == nil else { return [] }
        guard let last = chat.messages.last(where: { $0.role == "assistant" }) else { return [] }
        return BangCommand.suggestedCommands(in: last.text)
    }

    private func toggleExpanded(_ keyPath: WritableKeyPath<ChatRuntime, Set<String>>, id: String, paneId: UUID) {
        guard let chatId = paneChatId(paneId) else { return }
        updateChat(chatId) { chat in
            if chat[keyPath: keyPath].contains(id) {
                chat[keyPath: keyPath].remove(id)
            } else {
                chat[keyPath: keyPath].insert(id)
            }
        }
        publishSelection()
    }
}
