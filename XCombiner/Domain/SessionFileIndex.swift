import Foundation

struct SessionFile: Identifiable, Equatable, Sendable {
    var id: String { path }
    let path: String
    let name: String
}

enum SessionFileIndex {
    static func changedFiles(in messages: [ChatMessage]) -> [SessionFile] {
        var seen: Set<String> = []
        var files: [SessionFile] = []
        for card in messages.flatMap(\.cards) where card.kind == .edit {
            let path = (card.filePath ?? card.detail).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !path.isEmpty, seen.insert(path).inserted else { continue }
            files.append(SessionFile(path: path, name: URL(fileURLWithPath: path).lastPathComponent))
        }
        return files
    }
}
