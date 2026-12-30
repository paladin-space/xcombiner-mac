import Foundation

extension AppModel {
    func loadUsage(force: Bool = false) async {
        if isLoadingUsage { return }
        if usageSnapshot != nil && !force { return }
        guard let client else {
            usageLoadError = "Claude Code is not connected."
            return
        }
        isLoadingUsage = true
        usageLoadError = nil
        defer { isLoadingUsage = false }
        do {
            usageSnapshot = try await client.loadUsage()
        } catch {
            usageLoadError = error.localizedDescription
        }
    }
}
