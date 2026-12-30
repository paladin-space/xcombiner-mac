import Foundation

final class HelperProcess: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.xcombiner.helper")
    private var process: Process?
    private var stdin: FileHandle?
    private var buffer = Data()
    private var pending: [String: CheckedContinuation<Data, Error>] = [:]
    private var eventHandler: ((Data) -> Void)?
    private let nodePath: String
    private let helperRoot: URL

    init(nodePath: String, helperRoot: URL) {
        self.nodePath = nodePath
        self.helperRoot = helperRoot
    }

    func setEventHandler(_ handler: @escaping (Data) -> Void) {
        queue.sync { eventHandler = handler }
    }

    func start() throws {
        try queue.sync {
            if process?.isRunning == true { return }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: nodePath)
            process.arguments = [helperRoot.appendingPathComponent("src/main.mjs").path]
            process.currentDirectoryURL = helperRoot
            process.environment = ProcessPath.environment()
            let stdinPipe = Pipe()
            let stdoutPipe = Pipe()
            process.standardInput = stdinPipe
            process.standardOutput = stdoutPipe
            process.standardError = Pipe()
            stdoutPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                self?.ingest(handle.availableData)
            }
            process.terminationHandler = { [weak self] _ in
                self?.handleExit()
            }
            try process.run()
            self.process = process
            self.stdin = stdinPipe.fileHandleForWriting
        }
    }

    func request(_ payload: [String: Any]) async throws -> [String: Any] {
        try start()
        let id = UUID().uuidString
        var body = payload
        body["id"] = id
        let data = try await withCheckedThrowingContinuation { continuation in
            queue.async {
                self.pending[id] = continuation
                do {
                    try self.write(body)
                } catch {
                    self.pending[id] = nil
                    continuation.resume(throwing: error)
                }
            }
        }
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    func send(_ payload: [String: Any]) throws {
        try start()
        try queue.sync { try write(payload) }
    }

    private func write(_ payload: [String: Any]) throws {
        let data = try JSONSerialization.data(withJSONObject: payload)
        stdin?.write(data)
        stdin?.write(Data([0x0A]))
    }

    private func ingest(_ data: Data) {
        queue.async {
            guard !data.isEmpty else { return }
            self.buffer.append(data)
            while let range = self.buffer.range(of: Data([0x0A])) {
                let line = self.buffer.subdata(in: self.buffer.startIndex..<range.lowerBound)
                self.buffer.removeSubrange(self.buffer.startIndex..<range.upperBound)
                guard let object = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
                if let id = object["id"] as? String, let continuation = self.pending.removeValue(forKey: id) {
                    continuation.resume(returning: line)
                } else {
                    self.eventHandler?(line)
                }
            }
        }
    }

    private func handleExit() {
        queue.async {
            let error = NSError(domain: "XCombiner.Helper", code: 1, userInfo: [NSLocalizedDescriptionKey: "The Claude helper stopped."])
            for continuation in self.pending.values {
                continuation.resume(throwing: error)
            }
            self.pending.removeAll()
            self.eventHandler?(Data("{\"type\":\"helperCrashed\"}".utf8))
        }
    }
}
