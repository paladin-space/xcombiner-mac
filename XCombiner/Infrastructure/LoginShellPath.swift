import Darwin
import Foundation

enum LoginShellPath {
    static let marker = "__XCOMBINER_PATH__"

    static func parse(_ output: String) -> String? {
        let lines = output.split(whereSeparator: \.isNewline).map(String.init)
        guard let line = lines.last(where: { $0.contains(marker) }) else { return nil }
        guard let range = line.range(of: marker) else { return nil }
        let path = String(line[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard path.contains("/"), !path.contains("\n") else { return nil }
        return path
    }

    static func resolve(timeout: TimeInterval = 15) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lic", "print -r -- '\(marker)'\"$PATH\""]
        process.environment = probeEnvironment()
        process.standardInput = FileHandle.nullDevice
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice

        let output = LoginPathBuffer()
        stdout.fileHandleForReading.readabilityHandler = { output.append($0.availableData) }
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do {
            try process.run()
        } catch {
            return nil
        }

        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            _ = finished.wait(timeout: .now() + 0.05)
        }
        if process.isRunning {
            process.terminate()
            _ = finished.wait(timeout: .now() + 1)
        }
        if process.isRunning {
            kill(process.processIdentifier, SIGKILL)
            _ = finished.wait(timeout: .now() + 1)
        }
        stdout.fileHandleForReading.readabilityHandler = nil
        output.append(stdout.fileHandleForReading.readDataToEndOfFile())
        if let path = parse(output.string) {
            return path
        }
        guard !process.isRunning, process.terminationStatus == 0 else { return nil }
        return nil
    }

    private static func probeEnvironment() -> [String: String] {
        var values = ProcessInfo.processInfo.environment
        values["PATH"] = ProcessPath.enriched(values["PATH"])
        values["TERM"] = "dumb"
        return values
    }
}

private final class LoginPathBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    var string: String {
        lock.lock()
        defer { lock.unlock() }
        return String(data: data, encoding: .utf8) ?? ""
    }
}
