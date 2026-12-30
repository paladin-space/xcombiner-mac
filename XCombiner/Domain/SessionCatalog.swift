import CoreGraphics
import Foundation

struct SessionCatalog: Equatable, Sendable {
    var commands: [CatalogCommand]
    var tools: [CatalogTool]
    var servers: [CatalogMCPServer]
    var plugins: [CatalogPlugin]

    static let empty = SessionCatalog(commands: [], tools: [], servers: [], plugins: [])
}

struct CatalogCommand: Equatable, Identifiable, Sendable {
    var id: String { name }
    let name: String
    let description: String
    let argumentHint: String
    let aliases: [String]
    let builtin: Bool

    var sourceLabel: String {
        if builtin { return "Built-in" }
        if name.hasSuffix(" (MCP)") || name.hasPrefix("mcp__") { return "MCP" }
        return "Skill"
    }
}

struct CatalogTool: Equatable, Identifiable, Sendable {
    var id: String { server.isEmpty ? name : "\(server).\(name)" }
    let name: String
    let description: String
    let server: String
}

struct CatalogMCPServer: Equatable, Identifiable, Sendable {
    var id: String { name }
    let name: String
    let status: String
    let source: String
    let tools: [CatalogTool]
}

struct CatalogPlugin: Equatable, Identifiable, Sendable {
    var id: String { name }
    let name: String
    let version: String
}

struct SlashPaletteItem: Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    let detail: String
    let accessory: String
    let commandName: String?

    var height: CGFloat { detail.isEmpty ? 32 : 46 }
}
