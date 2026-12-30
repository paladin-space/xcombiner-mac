import Foundation

extension AppModel {
    var selectedModelTitle: String {
        ModelCatalog.displayName(for: modelName, in: availableModels)
    }

    var primaryModels: [CatalogModel] {
        ModelCatalog.primary(in: availableModels)
    }

    var overflowModels: [CatalogModel] {
        ModelCatalog.overflow(in: availableModels)
    }

    func loadAvailableModels() async {
        guard let client, let folder = selectedFolder else { return }
        guard trustStore.isTrusted(folder) else { return }
        if availableModelsFolder == folder.path, !availableModelsLoading, availableModels != ModelCatalog.fallback {
            return
        }
        if availableModelsFolder != folder.path {
            availableModels = ModelCatalog.fallback
        }
        availableModelsLoading = true
        defer { availableModelsLoading = false }
        do {
            let live = try await client.listModels(in: folder)
            availableModels = ModelCatalog.models(from: live)
            availableModelsFolder = folder.path
        } catch {
            if availableModels.isEmpty {
                availableModels = ModelCatalog.fallback
            }
        }
    }
}
