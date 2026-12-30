import SwiftUI

struct ModelMenu: View {
    @Bindable var model: AppModel
    var paneId: UUID
    @State private var showPicker = false
    @State private var showOlderModels = false

    private var paneModelName: String { model.paneViewState(paneId).modelName }

    var body: some View {
        Button(ModelCatalog.displayName(for: paneModelName, in: model.availableModels)) {
            model.focusPane(paneId)
            showPicker.toggle()
            Task { await model.loadAvailableModels() }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.muted)
        .popover(isPresented: $showPicker, arrowEdge: .bottom) {
            picker
        }
    }

    private var picker: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.availableModelsLoading && model.availableModels == ModelCatalog.fallback {
                Text("Loading models…")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
                    .padding(12)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(model.primaryModels) { item in
                        modelRow(item)
                    }
                    if !model.overflowModels.isEmpty {
                        olderModels
                    }
                }
                .padding(8)
            }
            .frame(maxHeight: 360)
        }
        .frame(width: 280)
        .background(Theme.card)
        .preferredColorScheme(.dark)
    }

    private var olderModels: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button {
                showOlderModels.toggle()
            } label: {
                HStack {
                    Text("Older models")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.muted)
                    Spacer()
                    Image(systemName: showOlderModels ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            if showOlderModels {
                ForEach(model.overflowModels) { item in
                    modelRow(item)
                }
            }
        }
    }

    private func modelRow(_ item: CatalogModel) -> some View {
        Button {
            model.requestModelChange(item.value)
            showPicker = false
        } label: {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.displayName)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.text)
                    if !item.description.isEmpty {
                        Text(item.description)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                if item.matches(paneModelName) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.top, 2)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(item.matches(paneModelName) ? Theme.accentSoft : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }
}
