import Foundation

enum SlashPaletteTab: String, CaseIterable, Identifiable, Sendable {
    case commands
    case tools
    case plugins

    var id: String { rawValue }

    var title: String {
        switch self {
        case .commands: return "Commands"
        case .tools: return "Tools"
        case .plugins: return "Plugins"
        }
    }
}

enum SlashPalette {
    static func isTypingCommand(_ draft: String) -> Bool {
        guard draft.hasPrefix("/"), !draft.contains("\n") else { return false }
        return !draft.dropFirst().contains(" ")
    }

    static func query(from draft: String) -> String {
        guard isTypingCommand(draft) else { return "" }
        return String(draft.dropFirst()).lowercased()
    }

    static func insertedDraft(for command: CatalogCommand) -> String {
        "/\(command.name) "
    }

    static func commands(in catalog: SessionCatalog, query: String) -> [CatalogCommand] {
        ranked(catalog.commands, query: query) { command in
            (command.name, command.aliases, [command.description, command.argumentHint])
        }
    }

    static func tools(in catalog: SessionCatalog, query: String) -> [CatalogTool] {
        ranked(mergedTools(in: catalog), query: query) { tool in
            (tool.name, [], [tool.description, tool.server])
        }
    }

    static func plugins(in catalog: SessionCatalog, query: String) -> [CatalogPlugin] {
        ranked(catalog.plugins, query: query) { plugin in
            (plugin.name, [], [plugin.version])
        }
    }

    static func pluginServers(in catalog: SessionCatalog, query: String) -> [CatalogMCPServer] {
        ranked(catalog.servers.filter { $0.source == "plugin" }, query: query) { server in
            (server.name, [], [server.status, server.source])
        }
    }

    static func highlightRanges(in text: String, query: String) -> [NSRange] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty, !text.isEmpty else { return [] }
        var ranges: [NSRange] = []
        var search = text.startIndex
        while search < text.endIndex,
              let found = text.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive], range: search..<text.endIndex) {
            ranges.append(NSRange(found, in: text))
            search = found.upperBound
        }
        return ranges
    }

    static func items(tab: SlashPaletteTab, catalog: SessionCatalog, query: String) -> [SlashPaletteItem] {
        switch tab {
        case .commands:
            return commands(in: catalog, query: query).map { command in
                SlashPaletteItem(
                    id: "command-\(command.name)",
                    title: "/\(command.name)",
                    detail: command.description,
                    accessory: command.argumentHint.isEmpty ? command.sourceLabel : command.argumentHint,
                    commandName: command.name
                )
            }
        case .tools:
            return tools(in: catalog, query: query).map { tool in
                SlashPaletteItem(
                    id: "tool-\(tool.id)",
                    title: tool.name,
                    detail: tool.description.isEmpty ? "Claude calls this tool when it needs it." : tool.description,
                    accessory: tool.server.isEmpty ? "Built-in" : tool.server,
                    commandName: nil
                )
            }
        case .plugins:
            let plugins = plugins(in: catalog, query: query).map { plugin in
                SlashPaletteItem(
                    id: "plugin-\(plugin.name)",
                    title: plugin.name,
                    detail: plugin.version.isEmpty ? "Loaded plugin" : "Version \(plugin.version)",
                    accessory: "Plugin",
                    commandName: nil
                )
            }
            let servers = pluginServers(in: catalog, query: query).map { server in
                SlashPaletteItem(
                    id: "server-\(server.name)",
                    title: server.name,
                    detail: server.tools.isEmpty ? server.status : "\(server.tools.count) tools · \(server.status)",
                    accessory: "Plugin MCP",
                    commandName: nil
                )
            }
            return plugins + servers
        }
    }

    static func itemCount(tab: SlashPaletteTab, catalog: SessionCatalog, query: String) -> Int {
        switch tab {
        case .commands: return commands(in: catalog, query: query).count
        case .tools: return tools(in: catalog, query: query).count
        case .plugins: return plugins(in: catalog, query: query).count + pluginServers(in: catalog, query: query).count
        }
    }

    static func movedSelection(_ selection: Int, delta: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return (selection + delta + count) % count
    }

    private static func mergedTools(in catalog: SessionCatalog) -> [CatalogTool] {
        var seen = Set<String>()
        var tools: [CatalogTool] = []
        for tool in catalog.tools + catalog.servers.flatMap(\.tools) {
            let key = tool.id
            guard seen.insert(key).inserted else { continue }
            tools.append(tool)
        }
        return tools
    }

    private static func ranked<Item>(
        _ items: [Item],
        query: String,
        fields: (Item) -> (name: String, aliases: [String], extra: [String])
    ) -> [Item] {
        guard !query.isEmpty else { return items }
        return items.enumerated().compactMap { index, item -> (Int, Int, Item)? in
            let parts = fields(item)
            guard let score = score(name: parts.name, aliases: parts.aliases, extra: parts.extra, query: query) else {
                return nil
            }
            return (score, index, item)
        }
        .sorted { lhs, rhs in
            if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
            return lhs.1 < rhs.1
        }
        .map(\.2)
    }

    private static func score(name: String, aliases: [String], extra: [String], query: String) -> Int? {
        let needle = query.lowercased()
        let title = name.lowercased()
        if title.hasPrefix(needle) { return 0 }
        if aliases.contains(where: { $0.lowercased().hasPrefix(needle) }) { return 1 }
        if title.contains(needle) { return 2 }
        if aliases.contains(where: { $0.lowercased().contains(needle) }) { return 3 }
        if extra.contains(where: { $0.lowercased().contains(needle) }) { return 4 }
        return nil
    }
}
