import Foundation

final class FileLock {
    private let handle: FileHandle

    init?(url: URL) {
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: Data())
        }
        guard let handle = try? FileHandle(forUpdating: url) else { return nil }
        let fd = handle.fileDescriptor
        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            try? handle.close()
            return nil
        }
        self.handle = handle
    }

    deinit {
        flock(handle.fileDescriptor, LOCK_UN)
        try? handle.close()
    }
}

enum AppSupportPaths {
    static func root() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("XCombiner", isDirectory: true)
    }

    static func sessionLock(sessionId: String) -> URL {
        root().appendingPathComponent("locks/\(sessionId).lock")
    }

    static func notesDatabase() -> URL {
        root().appendingPathComponent("notes.sqlite")
    }
}
