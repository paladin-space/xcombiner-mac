import Foundation

enum SessionSearch {
    static func matches(_ session: SessionSummary, query: String, projectName: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        return session.title.localizedCaseInsensitiveContains(needle)
            || projectName.localizedCaseInsensitiveContains(needle)
    }
}
