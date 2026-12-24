import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section("Claude Code") {
                Text(model.cliPath ?? "Not found")
                Text(model.cliVersion)
                if let warning = model.cliWarning {
                    Text(warning).foregroundStyle(.orange)
                }
            }
            Section("Sessions") {
                Stepper("Working sessions at once: \(model.concurrentLimit)", value: $model.concurrentLimit, in: 1...20)
                Stepper("Close idle chats after \(model.idleTimeoutMinutes) min", value: $model.idleTimeoutMinutes, in: 1...120)
                TextField("Default model", text: $model.modelName)
                TextField("Default effort", text: $model.effort)
                Picker("Permission mode", selection: $model.permissionMode) {
                    Text("Ask before tools").tag("default")
                    Text("Plan").tag("plan")
                    Text("Accept edits").tag("acceptEdits")
                }
            }
            Section("About") {
                Text("XCombiner is MIT licensed.")
                Text("XCombiner never sends model requests on its own.")
                Text("/compact uses plan limits and is never run automatically.")
            }
        }
        .padding(20)
        .frame(width: 460, height: 420)
    }
}
