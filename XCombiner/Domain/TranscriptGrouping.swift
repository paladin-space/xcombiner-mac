import Foundation

struct TranscriptTurnHeader: Equatable, Sendable {
    let timestamp: Date?
}

enum TranscriptItem: Equatable, Identifiable {
    case loadEarlier
    case user(id: String, text: String)
    case paste(id: String, text: String, expanded: Bool)
    case assistantText(id: String, text: String, header: TranscriptTurnHeader?)
    case toolGroup(id: String, summary: String, cards: [ChatCard], header: TranscriptTurnHeader?)
    case toolCall(id: String, card: ChatCard, label: String, header: TranscriptTurnHeader?)
    case toolDetail(id: String, card: ChatCard)
    case edit(id: String, card: ChatCard, path: String, counts: String, header: TranscriptTurnHeader?)
    case editDiff(id: String, card: ChatCard)
    case notice(id: String, text: String, header: TranscriptTurnHeader?)
    case failure(id: String, text: String, header: TranscriptTurnHeader?)
    case live(action: String, startedAt: Date, showsHeader: Bool)

    var id: String {
        switch self {
        case .loadEarlier: return "load-earlier"
        case .user(let id, _): return id
        case .paste(let id, _, _): return id
        case .assistantText(let id, _, _): return id
        case .toolGroup(let id, _, _, _): return id
        case .toolCall(let id, _, _, _): return id
        case .toolDetail(let id, _): return id
        case .edit(let id, _, _, _, _): return id
        case .editDiff(let id, _): return id
        case .notice(let id, _, _): return id
        case .failure(let id, _, _): return id
        case .live: return "live"
        }
    }

    var header: TranscriptTurnHeader? {
        switch self {
        case .assistantText(_, _, let header),
             .toolGroup(_, _, _, let header),
             .toolCall(_, _, _, let header),
             .edit(_, _, _, _, let header),
             .notice(_, _, let header),
             .failure(_, _, let header):
            return header
        default:
            return nil
        }
    }
}

enum TranscriptGrouping {
    static func build(
        messages: [ChatMessage],
        liveText: String,
        canLoadEarlier: Bool,
        isWorking: Bool,
        turnStartedAt: Date?,
        style: TranscriptStyle,
        projectPath: String,
        expandedGroups: Set<String>,
        expandedCalls: Set<String>,
        expandedPastes: Set<String>
    ) -> [TranscriptItem] {
        var items: [TranscriptItem] = []
        if canLoadEarlier { items.append(.loadEarlier) }

        let bound = ToolResultBinder.bind(messages)
        let visible = TranscriptFilter.visibleMessages(from: bound)
        let currentTurnStart = isWorking ? turnStartIndex(in: visible) : visible.count

        var index = 0
        while index < visible.count {
            if index >= currentTurnStart {
                items.append(contentsOf: liveTurnItems(
                    messages: Array(visible[currentTurnStart...]),
                    liveText: liveText,
                    startedAt: turnStartedAt ?? Date(),
                    style: style,
                    projectPath: projectPath,
                    expandedGroups: expandedGroups,
                    expandedCalls: expandedCalls
                ))
                break
            }
            let message = visible[index]
            if message.role == "user" {
                items.append(contentsOf: userItems(message, expandedPastes: expandedPastes))
                index += 1
                continue
            }
            let turn = assistantTurn(in: visible, from: index, until: currentTurnStart)
            items.append(contentsOf: renderTurn(
                turn.messages,
                style: style,
                projectPath: projectPath,
                expandedGroups: expandedGroups,
                expandedCalls: expandedCalls
            ))
            index = turn.end
        }

        if isWorking, currentTurnStart == visible.count {
            if !liveText.isEmpty {
                items.append(.assistantText(id: "live-text", text: liveText, header: TranscriptTurnHeader(timestamp: turnStartedAt)))
            }
            items.append(.live(action: liveAction(cards: [], liveText: liveText, projectPath: projectPath), startedAt: turnStartedAt ?? Date(), showsHeader: liveText.isEmpty))
        } else if !isWorking, !liveText.isEmpty {
            items.append(.assistantText(id: "live-text", text: liveText, header: TranscriptTurnHeader(timestamp: nil)))
        }
        return items
    }

    private static func turnStartIndex(in messages: [ChatMessage]) -> Int {
        if let lastUser = messages.lastIndex(where: { $0.role == "user" }) {
            return lastUser + 1
        }
        return 0
    }

    private static func assistantTurn(in messages: [ChatMessage], from start: Int, until limit: Int) -> (messages: [ChatMessage], end: Int) {
        var end = start
        while end < limit, messages[end].role != "user" {
            end += 1
        }
        return (Array(messages[start..<end]), end)
    }

    private static func userItems(_ message: ChatMessage, expandedPastes: Set<String>) -> [TranscriptItem] {
        let pasted = PastedContent.split(message.text)
        var items: [TranscriptItem] = []
        if !pasted.visible.isEmpty {
            items.append(.user(id: message.id, text: pasted.visible))
        } else if pasted.pastes.isEmpty, !message.text.isEmpty {
            items.append(.user(id: message.id, text: message.text))
        }
        for paste in pasted.pastes {
            let id = "\(message.id)-\(paste.id)"
            items.append(.paste(id: id, text: paste.text, expanded: expandedPastes.contains(id)))
        }
        return items
    }

    private static func liveTurnItems(
        messages: [ChatMessage],
        liveText: String,
        startedAt: Date,
        style: TranscriptStyle,
        projectPath: String,
        expandedGroups: Set<String>,
        expandedCalls: Set<String>
    ) -> [TranscriptItem] {
        let split = splitLiveTurn(messages)
        var items = renderTurn(
            split.settled,
            style: style,
            projectPath: projectPath,
            expandedGroups: expandedGroups,
            expandedCalls: expandedCalls
        )
        if !liveText.isEmpty {
            let header = items.isEmpty ? TranscriptTurnHeader(timestamp: Date()) : nil
            items.append(.assistantText(id: "live-text", text: liveText, header: header))
        }
        let showsHeader = !items.contains(where: { $0.header != nil })
        items.append(.live(action: liveAction(cards: split.liveCards, liveText: liveText, projectPath: projectPath), startedAt: startedAt, showsHeader: showsHeader))
        return items
    }

    private static func splitLiveTurn(_ messages: [ChatMessage]) -> (settled: [ChatMessage], liveCards: [ChatCard]) {
        var settled = messages
        var liveCards: [ChatCard] = []
        while let last = settled.last, last.role == "assistant", last.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !last.cards.isEmpty {
            let visibleCards = last.cards.filter(ToolPresentation.staysVisible)
            let hiddenCards = last.cards.filter { !ToolPresentation.staysVisible($0) }
            if hiddenCards.isEmpty { break }
            liveCards.insert(contentsOf: hiddenCards, at: 0)
            if visibleCards.isEmpty {
                settled.removeLast()
            } else {
                var kept = last
                kept.cards = visibleCards
                settled[settled.count - 1] = kept
                break
            }
        }
        return (settled, liveCards)
    }

    private static func renderTurn(
        _ messages: [ChatMessage],
        style: TranscriptStyle,
        projectPath: String,
        expandedGroups: Set<String>,
        expandedCalls: Set<String>
    ) -> [TranscriptItem] {
        var items: [TranscriptItem] = []
        var pending: [ChatCard] = []
        var headerUsed = false
        let timestamp = messages.first?.timestamp

        func header() -> TranscriptTurnHeader? {
            guard !headerUsed else { return nil }
            headerUsed = true
            return TranscriptTurnHeader(timestamp: timestamp)
        }

        func flushTools() {
            guard !pending.isEmpty else { return }
            let groupId = "group-" + pending.map(\.id).joined(separator: "-")
            if style == .detailed {
                for card in pending {
                    items.append(contentsOf: callItems(card, projectPath: projectPath, expandedCalls: expandedCalls, header: header()))
                }
            } else {
                items.append(.toolGroup(id: groupId, summary: ToolPresentation.summary(for: pending), cards: pending, header: header()))
                if expandedGroups.contains(groupId) {
                    for card in pending {
                        items.append(contentsOf: callItems(card, projectPath: projectPath, expandedCalls: expandedCalls, header: nil))
                    }
                }
            }
            pending.removeAll()
        }

        for message in messages {
            if !message.text.isEmpty {
                flushTools()
                items.append(.assistantText(id: message.id, text: message.text, header: header()))
            }
            for card in message.cards {
                if card.isError {
                    flushTools()
                    items.append(.failure(id: card.id, text: errorText(card, projectPath: projectPath), header: header()))
                    continue
                }
                if card.kind == .edit {
                    flushTools()
                    let counts = FileDiff.counts(for: card)
                    items.append(.edit(
                        id: card.id,
                        card: card,
                        path: ToolPresentation.relativePath(card.filePath ?? card.detail, projectPath: projectPath),
                        counts: "+\(counts.additions) −\(counts.deletions)",
                        header: header()
                    ))
                    continue
                }
                if ToolPresentation.alwaysVisibleTools.contains(card.title) {
                    flushTools()
                    items.append(.notice(id: card.id, text: noticeText(card), header: header()))
                    continue
                }
                pending.append(card)
            }
        }
        flushTools()
        return items
    }

    private static func callItems(
        _ card: ChatCard,
        projectPath: String,
        expandedCalls: Set<String>,
        header: TranscriptTurnHeader?
    ) -> [TranscriptItem] {
        var items: [TranscriptItem] = [
            .toolCall(id: card.id, card: card, label: ToolPresentation.label(for: card, projectPath: projectPath), header: header),
        ]
        if expandedCalls.contains(card.id) {
            items.append(.toolDetail(id: card.id + "-detail", card: card))
        }
        return items
    }

    private static func liveAction(cards: [ChatCard], liveText: String, projectPath: String) -> String {
        if let card = cards.last {
            return ToolPresentation.label(for: card, projectPath: projectPath)
        }
        if !liveText.isEmpty { return "Writing" }
        return "Working"
    }

    private static func errorText(_ card: ChatCard, projectPath: String) -> String {
        let label = ToolPresentation.label(for: card, projectPath: projectPath)
        if card.output.isEmpty { return label }
        return label + "\n" + card.output
    }

    private static func noticeText(_ card: ChatCard) -> String {
        if !card.detail.isEmpty { return card.detail }
        if !card.input.isEmpty { return card.input }
        return card.title
    }
}
