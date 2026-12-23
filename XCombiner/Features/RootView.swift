import SwiftUI

struct RootView: View {
    @Bindable var model: AppModel

    var body: some View {
        Group {
            switch model.screen {
            case .install:
                InstallView(model: model)
            case .login:
                LoginView(model: model)
            case .folder:
                FolderPickerView(model: model)
            case .workspace:
                WorkspaceView(model: model)
            }
        }
        .background(Theme.window)
        .task { await model.bootstrap() }
        .sheet(isPresented: Binding(
            get: { model.trustFolder != nil },
            set: { if !$0 { model.trustFolder = nil } }
        )) {
            TrustFolderView(model: model)
        }
        .alert("XCombiner", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}
