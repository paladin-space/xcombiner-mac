import Foundation

enum DroppedFiles {
    static let maxCount = 20

    static func mention(for url: URL, projectPath: String) -> String? {
        let file = url.standardizedFileURL
        guard file.isFileURL else { return nil }
        let path = displayPath(for: file, projectPath: projectPath)
        guard !path.isEmpty else { return nil }
        return "@" + quoted(path)
    }

    static func insert(_ mentions: [String], into draft: String) -> String {
        let addition = mentions.joined(separator: " ")
        guard !addition.isEmpty else { return draft }
        if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return addition
        }
        if draft.hasSuffix(" ") || draft.hasSuffix("\n") {
            return draft + addition
        }
        return draft + " " + addition
    }

    static func displayPath(for url: URL, projectPath: String) -> String {
        let filePath = url.standardizedFileURL.path
        let project = URL(fileURLWithPath: projectPath).standardizedFileURL.path
        guard !project.isEmpty, project != "/" else { return filePath }
        let prefix = project.hasSuffix("/") ? project : project + "/"
        if filePath == project { return url.lastPathComponent }
        if filePath.hasPrefix(prefix) {
            return String(filePath.dropFirst(prefix.count))
        }
        return filePath
    }

    static func quoted(_ path: String) -> String {
        let needsQuotes = path.contains { $0.isWhitespace || $0 == "\"" || $0 == "'" }
        guard needsQuotes else { return path }
        let escaped = path.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}
