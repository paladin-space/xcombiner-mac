import SwiftUI

struct TerminalPanelView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(folderName)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                Spacer()
                Button("Restart") { model.restartTerminal() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.muted)
                Button("Add to chat") { model.requestTerminalShare() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(model.canShareTerminal ? Theme.accent : Theme.muted)
                    .disabled(!model.canShareTerminal)
                    .help("Send the terminal output to Claude")
            }
            TerminalSurface(session: model.terminal)
                .background(Theme.codeBlock)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.stroke))
        }
        .padding(16)
        .onAppear { model.openTerminal() }
    }

    private var folderName: String {
        model.terminal.cwd?.lastPathComponent ?? model.selectedFolder?.lastPathComponent ?? "Terminal"
    }
}

private struct TerminalSurface: NSViewRepresentable {
    let session: TerminalSession

    func makeNSView(context: Context) -> NSView {
        session.attach()
        return session.container
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
