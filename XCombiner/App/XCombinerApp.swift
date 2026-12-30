import SwiftUI

@main
struct XCombinerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .frame(minWidth: 1180, minHeight: 720)
                .preferredColorScheme(.dark)
                .onAppear {
                    appDelegate.onOpenSession = { sessionId in
                        model.openSessionFromNotification(sessionId)
                    }
                    appDelegate.onPermissionAction = { sessionId, action, requestId in
                        Task { await model.answerPermissionFromNotification(sessionId: sessionId, action: action, requestId: requestId) }
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        Settings {
            SettingsView(model: model)
        }
        .commands {
            CommandGroup(after: .textEditing) {
                Button("Search chats") { model.requestSearchFocus() }
                    .keyboardShortcut("k", modifiers: .command)
                Button("Next chat that needs you") { model.selectNextWaiting() }
                    .keyboardShortcut("j", modifiers: .command)
                Button("Split chats") { model.toggleSplit() }
                    .keyboardShortcut("\\", modifiers: .command)
            }
        }
    }
}
