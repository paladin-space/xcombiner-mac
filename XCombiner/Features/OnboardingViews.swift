import SwiftUI

struct InstallView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 18) {
            Text("Claude Code is not installed")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Theme.text)
            Text("XCombiner works on top of Claude Code. Copy the install command and run it yourself.")
                .foregroundStyle(Theme.muted)
            Text("curl -fsSL https://claude.ai/install.sh | bash")
                .font(.system(.body, design: .monospaced))
                .padding(10)
                .background(Theme.card)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            Button("Check again") {
                Task { await model.bootstrap() }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(40)
    }
}

struct LoginView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 18) {
            Text("Connect Claude Code")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Theme.text)
            Text("XCombiner runs only on this Mac. There is no account to create.")
                .foregroundStyle(Theme.muted)
            if let path = model.cliPath {
                Text(path)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(Theme.muted)
            }
            Button(model.isBusy ? "Waiting for login…" : "Log in with Claude Code") {
                Task { await model.login(console: false) }
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.isBusy)
            Button("Log in with Console") {
                Task { await model.login(console: true) }
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.accent)
        }
        .padding(40)
    }
}

struct FolderPickerView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 18) {
            Text("Choose a folder")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Theme.text)
            Text("Claude works inside this folder. You can add more folders later.")
                .foregroundStyle(Theme.muted)
            Button("Choose a folder…") { model.chooseFolder() }
                .buttonStyle(.borderedProminent)
        }
        .padding(40)
    }
}

struct TrustFolderView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Trust this folder?")
                .font(.title2.weight(.semibold))
            Text("Non-interactive sessions skip Claude Code’s workspace trust dialog. XCombiner will load this folder’s CLAUDE.md, settings, skills, hooks, and MCP servers only after you trust it.")
                .foregroundStyle(.secondary)
            Text(model.trustFolder?.path ?? "")
                .font(.system(.body, design: .monospaced))
            HStack {
                Spacer()
                Button("Cancel") { model.trustFolder = nil }
                Button("Trust folder") {
                    Task { await model.confirmTrust() }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 480)
    }
}
