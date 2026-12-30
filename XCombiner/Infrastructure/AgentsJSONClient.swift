import Foundation

struct AgentsJSONClient: Sendable {
    let cliPath: String

    func fetch() async throws -> [ExternalAgent] {
        let path = cliPath
        return try await Task.detached(priority: .utility) {
            let result = try ProcessRunner.run(executable: path, arguments: ["agents", "--json"])
            guard let data = result.stdout.data(using: .utf8) else { return [] }
            let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] ?? []
            return rows.compactMap(Self.parse)
        }.value
    }

    private static func parse(_ row: [String: Any]) -> ExternalAgent? {
        guard let sessionId = row["sessionId"] as? String else { return nil }
        return ExternalAgent(
            sessionId: sessionId,
            cwd: row["cwd"] as? String ?? "",
            kind: row["kind"] as? String ?? "",
            status: (row["status"] as? String) ?? (row["state"] as? String) ?? "",
            waitingFor: row["waitingFor"] as? String,
            pid: row["pid"] as? Int
        )
    }
}
