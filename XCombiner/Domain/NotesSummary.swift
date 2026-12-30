import Foundation

enum NotesSummary {
    static let warning = "Summarize uses your Claude plan limits. XCombiner never runs it automatically."
    static let messageLimit = 400
    static let characterLimit = 60_000

    static let systemPrompt = """
    You write working notes for a software chat. The user will keep these notes next to the chat and edit them later.

    Use only facts from the provided transcript. If something is missing, omit it. Do not invent files, decisions, or next steps.

    Write in the same language as the user's messages.

    Return plain text with these headings, in this order:
    Goal
    Current state
    Decisions
    Changed files
    Open questions
    Next steps

    Keep each section short. Prefer bullets. Skip a section if the transcript has nothing for it.
    Do not use tools. Do not continue the original task. Do not address the user.
    """

    static func userPrompt(
        title: String,
        changedFiles: [String],
        messages: [ChatMessage],
        existingNotes: String,
        omittedEarlierMessages: Bool
    ) -> String {
        var sections: [String] = [
            "Chat title: \(title.isEmpty ? "Untitled chat" : title)",
        ]
        if omittedEarlierMessages {
            sections.append("Earlier messages were omitted. Summarize from the transcript below.")
        }
        if changedFiles.isEmpty {
            sections.append("Changed files: none recorded")
        } else {
            sections.append("Changed files:\n" + changedFiles.map { "- \($0)" }.joined(separator: "\n"))
        }
        let notes = existingNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notes.isEmpty {
            sections.append("Existing notes written by the user. Keep them in a final section titled Your notes:\n\(notes)")
        }
        sections.append("Transcript:\n\(transcript(from: messages))")
        return sections.joined(separator: "\n\n")
    }

    static func transcript(from messages: [ChatMessage]) -> String {
        let lines = messages.compactMap(line(for:))
        let joined = lines.joined(separator: "\n\n")
        guard joined.count > characterLimit else { return joined }
        let start = joined.index(joined.endIndex, offsetBy: -characterLimit)
        return "Earlier transcript omitted.\n\n" + String(joined[start...])
    }

    private static func line(for message: ChatMessage) -> String? {
        let role = message.role == "user" ? "User" : "Assistant"
        var parts: [String] = []
        let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            parts.append(text)
        }
        let edits = message.cards.compactMap { card -> String? in
            guard card.kind == .edit else { return nil }
            let path = (card.filePath ?? card.detail).trimmingCharacters(in: .whitespacesAndNewlines)
            return path.isEmpty ? nil : "Edited \(path)"
        }
        parts.append(contentsOf: edits)
        guard !parts.isEmpty else { return nil }
        return "\(role):\n\(parts.joined(separator: "\n"))"
    }
}
