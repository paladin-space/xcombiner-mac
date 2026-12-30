import SwiftUI

struct SlashPaletteView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            tabs
            Divider().overlay(Theme.stroke)
            content
        }
        .background(Theme.card)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.stroke))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            ForEach(SlashPaletteTab.allCases) { tab in
                Button(tab.title) { model.selectSlashTab(tab) }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(model.slashPaletteTab == tab ? Theme.text : Theme.muted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(model.slashPaletteTab == tab ? Theme.accentSoft : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
            }
            Spacer()
            Text("↑↓  ↵  esc")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var content: some View {
        if model.slashCatalogLoading && model.slashCatalog == .empty {
            status("Loading commands from this session…")
        } else if let error = model.slashCatalogError, model.slashCatalog == .empty {
            status(error)
        } else if items.isEmpty {
            status(emptyText)
        } else {
            SlashPaletteList(items: items, selection: model.slashSelection, query: model.slashQuery) { item in
                guard let name = item.commandName,
                      let command = model.slashCatalog.commands.first(where: { $0.name == name }) else { return }
                model.chooseSlashCommand(command)
            }
            .frame(height: listHeight)
            .padding(6)
            if model.slashPaletteTab == .tools, !items.contains(where: { $0.accessory == "Built-in" }) {
                status("Built-in tools appear after this chat's first turn.")
            }
        }
    }

    private var items: [SlashPaletteItem] {
        SlashPalette.items(tab: model.slashPaletteTab, catalog: model.slashCatalog, query: model.slashQuery)
    }

    private var listHeight: CGFloat {
        let rows = items.reduce(CGFloat(0)) { $0 + $1.height + 2 }
        return min(220, max(46, rows))
    }

    private var emptyText: String {
        if model.slashCatalogLoading { return "Loading…" }
        switch model.slashPaletteTab {
        case .commands: return "No matching commands"
        case .tools: return "No matching tools"
        case .plugins: return "No plugins loaded in this session"
        }
    }

    private func status(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12.5))
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 16)
    }
}
