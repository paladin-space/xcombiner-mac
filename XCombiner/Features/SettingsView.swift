import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var newAllowedCommand = ""
    @State private var tab: SettingsTab = .main

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.stroke).frame(height: 1)
            tabBar
            Rectangle().fill(Theme.stroke).frame(height: 1)
            if tab == .usage {
                UsageSettingsView(model: model)
            } else {
                mainSettings
            }
        }
        .frame(width: 640, height: 740)
        .background(Theme.window)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Settings")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(tab == .usage ? "Claude plan limits and local usage on this Mac." : "These options apply to every chat in XCombiner.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
            }
            Spacer()
            Button("Done") { model.showSettings = false }
                .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            settingsTab("Main", .main)
            settingsTab("Usage", .usage)
        }
    }

    private func settingsTab(_ title: String, _ value: SettingsTab) -> some View {
        Button {
            tab = value
        } label: {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(tab == value ? Theme.text : Theme.muted)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(tab == value ? Theme.accent : Color.clear)
                        .frame(height: 2)
                }
        }
        .buttonStyle(.plain)
    }

    private var mainSettings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                cliSection
                transcriptSection
                sessionsSection
                allowedCommandsSection
                alwaysAllowSection
                aboutSection
            }
            .padding(24)
        }
    }

    private var cliSection: some View {
        settingsCard("Claude Code") {
            labeledValue("CLI", model.cliPath ?? "Not found")
            labeledValue("Version", model.cliVersion.isEmpty ? "Unknown" : model.cliVersion)
            if let warning = model.cliWarning {
                Text(warning)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.wait)
            }
        }
    }

    private var transcriptSection: some View {
        settingsCard("Transcript") {
            labeledRow("Tool activity") {
                Picker("Tool activity", selection: Binding(
                    get: { model.transcriptStyle },
                    set: { model.setTranscriptStyle($0) }
                )) {
                    Text("Compact").tag(TranscriptStyle.compact)
                    Text("Detailed").tag(TranscriptStyle.detailed)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 220)
            }
        }
    }

    private var sessionsSection: some View {
        settingsCard("Sessions") {
            labeledRow("Working sessions at once") {
                Stepper("\(model.concurrentLimit)", value: $model.concurrentLimit, in: 1...20)
                    .frame(width: 120)
            }
            labeledRow("Close idle chats after") {
                Stepper("\(model.idleTimeoutMinutes) min", value: $model.idleTimeoutMinutes, in: 1...120)
                    .frame(width: 140)
            }
            labeledRow("Default model") {
                TextField("haiku", text: $model.modelName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
            }
            labeledRow("Default effort") {
                TextField("low", text: $model.effort)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
            }
            labeledRow("Permission mode") {
                Picker("Permission mode", selection: $model.permissionMode) {
                    Text("Ask before tools").tag("default")
                    Text("Plan").tag("plan")
                    Text("Accept edits").tag("acceptEdits")
                }
                .labelsHidden()
                .frame(width: 180)
            }
            labeledRow("Action notifications") {
                Toggle("Notify when a chat needs you", isOn: Binding(
                    get: { model.actionNotificationsEnabled },
                    set: { model.setActionNotificationsEnabled($0) }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
            }
        }
    }

    private var allowedCommandsSection: some View {
        settingsCard("Allowed commands") {
            Text("These shell commands run without asking. A chained command still asks unless every part is allowed.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)
            HStack(spacing: 8) {
                TextField("grep, cd, git status", text: $newAllowedCommand)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addAllowedCommand)
                Button("Add") { addAllowedCommand() }
                    .disabled(AllowedCommand.rule(from: newAllowedCommand) == nil)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(AllowedCommand.suggestions, id: \.self) { command in
                    Button(command) {
                        model.addAllowedCommand(command)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.accent)
                    .disabled(model.allowedCommandRules.contains { AllowedCommand.displayName(for: $0) == command })
                }
            }
            if model.allowedCommandRules.isEmpty {
                Text("No allowed commands yet.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.chatText)
            } else {
                ruleList(model.allowedCommandRules, title: AllowedCommand.displayName(for:))
            }
        }
    }

    private var alwaysAllowSection: some View {
        settingsCard("Always allowed") {
            Text("Always allow saves a rule for every chat. Remove a rule here to be asked again.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)
            if model.otherAlwaysAllowRules.isEmpty {
                Text("No saved rules yet.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.chatText)
            } else {
                ruleList(model.otherAlwaysAllowRules, title: { $0.displayText })
            }
        }
    }

    private func ruleList(_ rules: [AlwaysAllowRule], title: @escaping (AlwaysAllowRule) -> String) -> some View {
        VStack(spacing: 0) {
            ForEach(rules) { rule in
                HStack {
                    Text(title(rule))
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(Theme.chatText)
                    Spacer()
                    Button("Remove") { model.removeAlwaysAllowRule(rule) }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.muted)
                }
                .padding(.vertical, 8)
                if rule.id != rules.last?.id {
                    Rectangle().fill(Theme.stroke).frame(height: 1)
                }
            }
        }
    }

    private func addAllowedCommand() {
        model.addAllowedCommand(newAllowedCommand)
        newAllowedCommand = ""
    }

    private var aboutSection: some View {
        settingsCard("About") {
            aboutLine("XCombiner is MIT licensed.")
            aboutLine("XCombiner never sends model requests on its own.")
            aboutLine("/compact uses plan limits and is never run automatically.")
        }
    }

    private func settingsCard(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.text)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.stroke))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func labeledValue(_ label: String, _ value: String) -> some View {
        labeledRow(label) {
            Text(value)
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(Theme.chatText)
                .textSelection(.enabled)
                .lineLimit(2)
        }
    }

    private func labeledRow(_ label: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(alignment: .center, spacing: 16) {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
                .frame(width: 190, alignment: .leading)
            control()
            Spacer(minLength: 0)
        }
    }

    private func aboutLine(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(Theme.chatText)
    }
}

private enum SettingsTab {
    case main
    case usage
}
