import Foundation

final class FolderTrustStore {
    private let defaults: UserDefaults
    private let key = "trustedFolderPaths"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func isTrusted(_ folder: URL) -> Bool {
        trustedPaths().contains(normalized(folder))
    }

    func trust(_ folder: URL) {
        var paths = trustedPaths()
        paths.insert(normalized(folder))
        defaults.set(Array(paths).sorted(), forKey: key)
    }

    private func trustedPaths() -> Set<String> {
        Set(defaults.stringArray(forKey: key) ?? [])
    }

    private func normalized(_ folder: URL) -> String {
        folder.standardizedFileURL.path
    }
}
