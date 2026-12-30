import AppKit
import Foundation
import SwiftTerm

@MainActor
final class TerminalSession: NSObject, LocalProcessTerminalViewDelegate {
    let container: NSView = {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = TerminalStyle.background.cgColor
        return view
    }()
    private(set) var chatId: String?
    private(set) var cwd: URL?
    private(set) var lastCommand: String?
    private(set) var isRunning = false
    var onOutput: (() -> Void)?

    private var terminal: LocalProcessTerminalView?
    private var pendingCommand: String?
    private var commandFlush: Task<Void, Never>?

    func prepare(chatId: String, cwd: URL) {
        if isRunning, self.chatId == chatId, self.cwd == cwd {
            attach()
            return
        }
        if isRunning {
            stop()
        }
        self.chatId = chatId
        self.cwd = cwd
        lastCommand = nil
        start()
    }

    func rekey(from oldId: String, to newId: String) {
        guard chatId == oldId else { return }
        chatId = newId
    }

    func run(_ command: String) {
        pendingCommand = command
        lastCommand = command
        start()
        scheduleCommandFlush()
    }

    func restart() {
        stop()
        lastCommand = nil
        start()
    }

    func focus() {
        guard let terminal else { return }
        terminal.window?.makeFirstResponder(terminal)
    }

    func bufferText() -> String {
        guard let terminal else { return "" }
        let data = terminal.getBufferAsData(kind: .normal)
        return String(data: data, encoding: .utf8) ?? ""
    }

    func attach() {
        guard let terminal else { return }
        if terminal.superview !== container {
            terminal.removeFromSuperview()
            terminal.frame = container.bounds
            terminal.autoresizingMask = [.width, .height]
            container.addSubview(terminal)
        }
    }

    private func start() {
        guard let cwd else { return }
        if terminal == nil {
            let view = LocalProcessTerminalView(frame: container.bounds)
            view.processDelegate = self
            TerminalStyle.apply(to: view)
            terminal = view
        }
        attach()
        guard let terminal, !isRunning else { return }
        terminal.startProcess(
            executable: "/bin/zsh",
            args: ["-l"],
            environment: environment(),
            execName: "zsh",
            currentDirectory: cwd.path
        )
        isRunning = true
        terminal.setProcessOutputHandler { [weak self] in
            Task { @MainActor in
                self?.noteOutput()
            }
        }
        scheduleCommandFlush()
    }

    private func stop() {
        commandFlush?.cancel()
        commandFlush = nil
        pendingCommand = nil
        terminal?.setProcessOutputHandler(nil)
        terminal?.terminate()
        terminal?.removeFromSuperview()
        terminal = nil
        isRunning = false
    }

    private func scheduleCommandFlush() {
        commandFlush?.cancel()
        commandFlush = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            flushPendingCommand()
        }
    }

    private func noteOutput() {
        flushPendingCommand()
        onOutput?()
    }

    private func flushPendingCommand() {
        guard let command = pendingCommand, let terminal, isRunning else { return }
        pendingCommand = nil
        terminal.send(txt: command + "\n")
        focus()
    }

    private func environment() -> [String] {
        var values = ProcessPath.environment()
        values["TERM"] = "xterm-256color"
        values["COLORTERM"] = "truecolor"
        return values.map { "\($0.key)=\($0.value)" }
    }

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        isRunning = false
        onOutput?()
    }
}

private enum TerminalStyle {
    static let background = NSColor(calibratedRed: 0.071, green: 0.071, blue: 0.078, alpha: 1)
    static let foreground = NSColor(calibratedRed: 0.894, green: 0.894, blue: 0.910, alpha: 1)
    static let accent = NSColor(calibratedRed: 0.039, green: 0.518, blue: 1.0, alpha: 1)
    static let text = NSColor(calibratedRed: 0.961, green: 0.961, blue: 0.969, alpha: 1)

    static func apply(to view: LocalProcessTerminalView) {
        view.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        view.nativeForegroundColor = foreground
        view.nativeBackgroundColor = background
        view.caretColor = accent
        view.caretTextColor = background
        view.selectedTextBackgroundColor = accent.withAlphaComponent(0.35)
        view.selectedTextForegroundColor = text
        view.installColors(palette)
    }

    private static let palette: [SwiftTerm.Color] = [
        rgb(0x1C, 0x1C, 0x20),
        rgb(0xE0, 0x6C, 0x75),
        rgb(0x6F, 0xDC, 0x8C),
        rgb(0xFF, 0xD0, 0x8A),
        rgb(0x0A, 0x84, 0xFF),
        rgb(0xC7, 0x92, 0xEA),
        rgb(0x6C, 0xB6, 0xFF),
        rgb(0xE4, 0xE4, 0xE8),
        rgb(0x5C, 0x5C, 0x66),
        rgb(0xF0, 0x8A, 0x90),
        rgb(0x8E, 0xE6, 0xA4),
        rgb(0xFF, 0xE0, 0xB0),
        rgb(0x5A, 0xA8, 0xFF),
        rgb(0xD7, 0xB0, 0xF2),
        rgb(0x96, 0xCB, 0xFF),
        rgb(0xF5, 0xF5, 0xF7),
    ]

    private static func rgb(_ red: UInt16, _ green: UInt16, _ blue: UInt16) -> SwiftTerm.Color {
        SwiftTerm.Color(red: red * 257, green: green * 257, blue: blue * 257)
    }
}
