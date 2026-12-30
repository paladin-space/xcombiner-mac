import Foundation
import SQLite3

final class NotesStore {
    private let root: URL
    private var database: OpaquePointer?
    private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(root: URL = AppSupportPaths.root()) {
        self.root = root
        openDatabase()
        createSchema()
        migrateLegacyTextFiles()
    }

    deinit {
        sqlite3_close(database)
    }

    func load(sessionId: String) -> String {
        guard let database else { return "" }
        let sql = "SELECT body FROM notes WHERE session_id = ? LIMIT 1;"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { return "" }
        defer { sqlite3_finalize(statement) }
        bind(sessionId, to: statement, index: 1)
        guard sqlite3_step(statement) == SQLITE_ROW, let bytes = sqlite3_column_text(statement, 0) else {
            return ""
        }
        return String(cString: bytes)
    }

    func save(sessionId: String, text: String) {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            delete(sessionId: sessionId)
            return
        }
        guard let database else { return }
        let sql = """
        INSERT INTO notes (session_id, body, updated_at) VALUES (?, ?, ?)
        ON CONFLICT(session_id) DO UPDATE SET body = excluded.body, updated_at = excluded.updated_at;
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(statement) }
        bind(sessionId, to: statement, index: 1)
        bind(text, to: statement, index: 2)
        sqlite3_bind_double(statement, 3, Date().timeIntervalSince1970)
        sqlite3_step(statement)
    }

    func move(from oldId: String, to newId: String) {
        guard oldId != newId else { return }
        let existing = load(sessionId: newId)
        let previous = load(sessionId: oldId)
        if existing.isEmpty, !previous.isEmpty {
            save(sessionId: newId, text: previous)
        }
        delete(sessionId: oldId)
    }

    private func openDatabase() {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("notes.sqlite")
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(url.path, &database, flags, nil) != SQLITE_OK {
            sqlite3_close(database)
            database = nil
        }
        execute("PRAGMA journal_mode=WAL;")
        execute("PRAGMA foreign_keys=ON;")
    }

    private func createSchema() {
        execute(
            """
            CREATE TABLE IF NOT EXISTS notes (
              session_id TEXT PRIMARY KEY NOT NULL,
              body TEXT NOT NULL,
              updated_at REAL NOT NULL
            );
            """
        )
    }

    private func migrateLegacyTextFiles() {
        let legacyDirectory = root.appendingPathComponent("notes", isDirectory: true)
        guard FileManager.default.fileExists(atPath: legacyDirectory.path) else { return }
        let files = (try? FileManager.default.contentsOfDirectory(at: legacyDirectory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "txt" {
            let sessionId = file.deletingPathExtension().lastPathComponent
            let body = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            if load(sessionId: sessionId).isEmpty, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                save(sessionId: sessionId, text: body)
            }
        }
        let archived = root.appendingPathComponent("notes-legacy", isDirectory: true)
        if FileManager.default.fileExists(atPath: archived.path) {
            try? FileManager.default.removeItem(at: legacyDirectory)
        } else {
            try? FileManager.default.moveItem(at: legacyDirectory, to: archived)
        }
    }

    private func delete(sessionId: String) {
        guard let database else { return }
        let sql = "DELETE FROM notes WHERE session_id = ?;"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(statement) }
        bind(sessionId, to: statement, index: 1)
        sqlite3_step(statement)
    }

    private func execute(_ sql: String) {
        guard let database else { return }
        sqlite3_exec(database, sql, nil, nil, nil)
    }

    private func bind(_ value: String, to statement: OpaquePointer?, index: Int32) {
        sqlite3_bind_text(statement, index, value, -1, sqliteTransient)
    }
}
