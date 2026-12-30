import AppKit
import SwiftUI

struct InstallView: View {
    @Bindable var model: AppModel
    @State private var copied = false

    var body: some View {
        VStack(spacing: 26) {
            Spacer()
            VStack(spacing: 10) {
                Text("Claude Code is not installed")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(Theme.text)
                Text("XCombiner works on top of Claude Code. Copy the install command and run it yourself.")
                    .foregroundStyle(Theme.muted)
            }
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(installCommand)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Spacer()
                    Button(copied ? "Copied" : "Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(installCommand, forType: .string)
                        copied = true
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
                .background(Theme.window)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.stroke))
                Button("Copy and open Terminal") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(installCommand, forType: .string)
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"))
                    copied = true
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Button("Check again") {
                    Task { await model.bootstrap() }
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.accent)
            }
            .padding(20)
            .frame(width: 500)
            .background(Theme.card)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.stroke))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            Text("XCombiner does not install anything without you. You run the command yourself.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.window)
    }

    private var installCommand: String {
        "curl -fsSL https://claude.ai/install.sh | bash"
    }
}

struct LoginView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 26) {
            Spacer()
            VStack(spacing: 10) {
                Text("Connect Claude Code")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(Theme.text)
                Text("XCombiner runs only on this Mac. There is no account to create.")
                    .foregroundStyle(Theme.muted)
            }
            VStack(alignment: .leading, spacing: 18) {
                if let path = model.cliPath {
                    Label {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Claude Code is installed").font(.system(size: 14, weight: .semibold))
                            Text(path).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.muted)
                        }
                    } icon: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.ok)
                    }
                }
                Button(model.isBusy ? "Waiting for login…" : "Log in with Claude Code") {
                    Task { await model.login(console: false) }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(model.isBusy)
                Button("Log in with Console") {
                    Task { await model.login(console: true) }
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.accent)
            }
            .padding(20)
            .frame(width: 440)
            .background(Theme.card)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.stroke))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            Text("Open source. XCombiner does not store your login. Claude Code keeps it.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.window)
    }
}

struct FolderPickerView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Text("Choose a folder")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Theme.text)
            Text("Claude works inside this folder. You can add more folders later.")
                .foregroundStyle(Theme.muted)
            Button("Choose a folder…") { model.chooseFolder() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.window)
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
