import Foundation

enum CodeLanguage {
    private static let aliases: [String: String] = [
        "ts": "typescript",
        "tsx": "typescript",
        "js": "javascript",
        "jsx": "javascript",
        "mjs": "javascript",
        "cjs": "javascript",
        "py": "python",
        "rb": "ruby",
        "sh": "bash",
        "zsh": "bash",
        "shell": "bash",
        "yml": "yaml",
        "md": "markdown",
        "objc": "objectivec",
        "objective-c": "objectivec",
        "c++": "cpp",
        "c#": "csharp",
        "cs": "csharp",
        "kt": "kotlin",
        "rs": "rust",
        "golang": "go",
        "htm": "xml",
        "html": "xml",
    ]

    private static let extensions: [String: String] = [
        "swift": "swift",
        "ts": "typescript",
        "tsx": "typescript",
        "js": "javascript",
        "jsx": "javascript",
        "mjs": "javascript",
        "cjs": "javascript",
        "py": "python",
        "rb": "ruby",
        "go": "go",
        "rs": "rust",
        "java": "java",
        "kt": "kotlin",
        "kts": "kotlin",
        "c": "c",
        "h": "c",
        "cpp": "cpp",
        "cc": "cpp",
        "cxx": "cpp",
        "hpp": "cpp",
        "cs": "csharp",
        "json": "json",
        "yml": "yaml",
        "yaml": "yaml",
        "md": "markdown",
        "markdown": "markdown",
        "sh": "bash",
        "bash": "bash",
        "zsh": "bash",
        "css": "css",
        "scss": "scss",
        "html": "xml",
        "htm": "xml",
        "xml": "xml",
        "sql": "sql",
        "toml": "ini",
        "ini": "ini",
        "plist": "xml",
        "gradle": "gradle",
        "php": "php",
        "r": "r",
        "lua": "lua",
        "dart": "dart",
    ]

    static func highlightName(forFence fence: String?) -> String? {
        guard let fence, !fence.isEmpty else { return nil }
        if isDiffFence(fence) { return "diff" }
        return aliases[fence] ?? fence
    }

    static func highlightName(forPath path: String?) -> String? {
        guard let path, !path.isEmpty else { return nil }
        let name = URL(fileURLWithPath: path).lastPathComponent.lowercased()
        if name == "dockerfile" { return "dockerfile" }
        if name == "makefile" { return "makefile" }
        let ext = URL(fileURLWithPath: name).pathExtension
        guard !ext.isEmpty else { return nil }
        return extensions[ext]
    }

    static func isDiffFence(_ fence: String?) -> Bool {
        guard let fence else { return false }
        return fence == "diff" || fence == "patch" || fence == "udiff"
    }
}
