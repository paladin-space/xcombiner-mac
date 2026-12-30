import Foundation

enum TranscriptRow: Equatable, Identifiable {
    case loadEarlier
    case message(ChatMessage)
    case live(String)

    var id: String {
        switch self {
        case .loadEarlier: return "load-earlier"
        case .message(let message): return message.id
        case .live: return "live"
        }
    }
}

enum TranscriptRows {
    static func build(messages: [ChatMessage], liveText: String, canLoadEarlier: Bool) -> [TranscriptRow] {
        var rows: [TranscriptRow] = []
        if canLoadEarlier { rows.append(.loadEarlier) }
        rows.append(contentsOf: messages.map(TranscriptRow.message))
        if !liveText.isEmpty { rows.append(.live(liveText)) }
        return rows
    }
}
