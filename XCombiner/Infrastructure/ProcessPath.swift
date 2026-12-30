import Foundation

enum ProcessPath {
    private static let cache = LoginPathCache()

    static func prepareLoginPath() {
        cache.prepare()
    }

    static func environment(
        base: [String: String] = ProcessInfo.processInfo.environment,
        home: String = NSHomeDirectory()
    ) -> [String: String] {
        var values = base
        values["PATH"] = currentPath(base["PATH"], home: home)
        return values
    }

    static func currentPath(_ path: String?, home: String = NSHomeDirectory()) -> String {
        if let resolved = cache.resolvedPath() {
            return resolved
        }
        return enriched(path, home: home)
    }

    static func enriched(_ path: String?, home: String = NSHomeDirectory()) -> String {
        var directories = (path ?? "").split(separator: ":").map(String.init).filter { !$0.isEmpty }
        for directory in fallbacks(home: home) where !directories.contains(directory) {
            directories.insert(directory, at: 0)
        }
        return directories.joined(separator: ":")
    }

    private static func fallbacks(home: String) -> [String] {
        [
            home + "/.local/bin",
            "/usr/local/bin",
            "/opt/homebrew/bin",
        ]
    }
}

private final class LoginPathCache: @unchecked Sendable {
    private let lock = NSLock()
    private var path: String?
    private var resolved = false
    private var resolving = false

    func prepare() {
        lock.lock()
        if resolved {
            lock.unlock()
            return
        }
        if resolving {
            lock.unlock()
            waitUntilResolved()
            return
        }
        resolving = true
        lock.unlock()
        let next = LoginShellPath.resolve()
        lock.lock()
        path = next
        resolved = true
        resolving = false
        lock.unlock()
    }

    func resolvedPath() -> String? {
        prepare()
        lock.lock()
        defer { lock.unlock() }
        guard let path, !path.isEmpty else { return nil }
        return path
    }

    private func waitUntilResolved() {
        while true {
            lock.lock()
            let done = resolved
            lock.unlock()
            if done { return }
            Thread.sleep(forTimeInterval: 0.05)
        }
    }
}
