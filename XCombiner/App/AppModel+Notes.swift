import Foundation

extension AppModel {
    var canSummarizeNotes: Bool {
        selectedSessionId != nil && client != nil && !isSummarizingNotes
    }

    func requestNotesSummary() {
        guard canSummarizeNotes else { return }
        showNotesSummaryConfirm = true
    }

    func confirmNotesSummary() async {
        showNotesSummaryConfirm = false
        await generateNotesSummary()
    }

    func applyNotesSummary(replacingExisting: Bool) {
        let draft = notesSummaryDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !draft.isEmpty else {
            discardNotesSummary()
            return
        }
        if replacingExisting || notesText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            notesText = draft
        } else {
            notesText = notesText.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n" + draft
        }
        saveNotes()
        discardNotesSummary()
    }

    func discardNotesSummary() {
        notesSummaryDraft = ""
        showNotesSummaryPreview = false
    }

    private func generateNotesSummary() async {
        guard let sessionId = selectedSessionId, let chat = selectedChat(), let client else { return }
        isSummarizingNotes = true
        defer { isSummarizingNotes = false }
        do {
            let tail = try await client.loadLatestMessages(
                sessionId: sessionId,
                in: chat.cwd,
                limit: NotesSummary.messageLimit
            )
            let prompt = NotesSummary.userPrompt(
                title: selectedSession?.title ?? "Untitled chat",
                changedFiles: SessionFileIndex.changedFiles(in: tail.messages).map(\.path),
                messages: tail.messages,
                existingNotes: notesText,
                omittedEarlierMessages: tail.offset > 0
            )
            let summary = try await client.summarize(
                prompt: prompt,
                systemPrompt: NotesSummary.systemPrompt,
                cwd: chat.cwd,
                model: "haiku",
                effort: "low"
            )
            notesSummaryDraft = summary
            if notesText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                applyNotesSummary(replacingExisting: true)
            } else {
                showNotesSummaryPreview = true
            }
        } catch {
            errorMessage = "Notes could not be summarized. \(error.localizedDescription)"
        }
    }
}
