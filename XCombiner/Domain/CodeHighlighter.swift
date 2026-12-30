import AppKit
import Foundation
import Highlighter

enum CodeHighlighter {
    private static let engine = Engine()

    static func attributed(_ code: String, language: String?) -> NSAttributedString {
        engine.highlight(code, language: language) ?? plain(code)
    }

    static func plain(_ code: String) -> NSAttributedString {
        NSAttributedString(string: code, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            .foregroundColor: NSColor(calibratedRed: 0.961, green: 0.961, blue: 0.969, alpha: 1),
        ])
    }

    private final class Engine: @unchecked Sendable {
        private let lock = NSLock()
        private let highlighter: Highlighter?

        init() {
            let highlighter = Highlighter()
            highlighter?.setTheme("atom-one-dark", withFont: "Menlo", ofSize: 12)
            highlighter?.theme.setCodeFont(NSFont.monospacedSystemFont(ofSize: 12, weight: .regular))
            self.highlighter = highlighter
        }

        func highlight(_ code: String, language: String?) -> NSAttributedString? {
            lock.lock()
            defer { lock.unlock() }
            guard let highlighter else { return nil }
            let resolved = CodeLanguage.highlightName(forFence: language)
            if let resolved, highlighter.supportedLanguages().contains(resolved) {
                return highlighter.highlight(code, as: resolved)
            }
            return highlighter.highlight(code)
        }
    }
}
