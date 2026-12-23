import SwiftUI

@main
struct XCombinerApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .frame(minWidth: 1100, minHeight: 720)
                .preferredColorScheme(.dark)
        }
        Settings {
            SettingsView(model: model)
        }
    }
}
