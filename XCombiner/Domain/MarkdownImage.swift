import AppKit
import Foundation

extension Notification.Name {
    static let markdownImageDidLoad = Notification.Name("markdownImageDidLoad")
}

enum MarkdownImage {
    static let maxWidth: CGFloat = 640
    static let maxHeight: CGFloat = 420

    static func image(source: String, projectPath: String) -> NSImage? {
        ImageStore.shared.image(source: source, projectPath: projectPath)
    }

    static func attachment(source: String, alt: String, projectPath: String) -> NSAttributedString {
        if let image = image(source: source, projectPath: projectPath) {
            let attachment = NSTextAttachment()
            attachment.image = image
            attachment.bounds = CGRect(origin: .zero, size: fittedSize(image.size))
            return NSAttributedString(attachment: attachment)
        }
        let label = alt.isEmpty ? source : alt
        return NSAttributedString(string: label, attributes: [
            .font: NSFont.systemFont(ofSize: 13.5),
            .foregroundColor: NSColor(Theme.muted),
        ])
    }

    static func fittedSize(_ size: NSSize) -> NSSize {
        guard size.width > 0, size.height > 0 else { return NSSize(width: 1, height: 1) }
        let scale = min(1, maxWidth / size.width, maxHeight / size.height)
        return NSSize(width: ceil(size.width * scale), height: ceil(size.height * scale))
    }

    static func resolvedURL(source: String, projectPath: String) -> URL? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("data:") { return URL(string: trimmed) }
        if let url = URL(string: trimmed), let scheme = url.scheme, !scheme.isEmpty {
            return url
        }
        if trimmed.hasPrefix("/") {
            return URL(fileURLWithPath: trimmed)
        }
        if trimmed.hasPrefix("~/") {
            return URL(fileURLWithPath: NSString(string: trimmed).expandingTildeInPath)
        }
        guard !projectPath.isEmpty else { return URL(fileURLWithPath: trimmed) }
        return URL(fileURLWithPath: projectPath).appendingPathComponent(trimmed)
    }
}

private final class ImageStore: @unchecked Sendable {
    static let shared = ImageStore()

    private let lock = NSLock()
    private var images: [String: NSImage] = [:]
    private var pending: Set<String> = []

    func image(source: String, projectPath: String) -> NSImage? {
        let key = projectPath + "|" + source
        lock.lock()
        if let cached = images[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        guard let url = MarkdownImage.resolvedURL(source: source, projectPath: projectPath) else { return nil }
        if url.isFileURL || url.scheme == "data" {
            guard let image = loadLocal(url) else { return nil }
            store(image, key: key)
            return image
        }
        if url.scheme == "http" || url.scheme == "https" {
            fetchRemote(url, key: key)
        }
        return nil
    }

    private func loadLocal(_ url: URL) -> NSImage? {
        if url.scheme == "data" {
            guard let data = try? Data(contentsOf: url) else { return nil }
            return NSImage(data: data)
        }
        return NSImage(contentsOf: url)
    }

    private func fetchRemote(_ url: URL, key: String) {
        lock.lock()
        let alreadyPending = pending.contains(key)
        if !alreadyPending { pending.insert(key) }
        lock.unlock()
        guard !alreadyPending else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let self else { return }
            defer {
                self.lock.lock()
                self.pending.remove(key)
                self.lock.unlock()
            }
            guard let data, let image = NSImage(data: data) else { return }
            self.store(image, key: key)
            DispatchQueue.main.async {
                AttributedTextCache.shared.invalidateText()
                NotificationCenter.default.post(name: .markdownImageDidLoad, object: nil)
            }
        }.resume()
    }

    private func store(_ image: NSImage, key: String) {
        lock.lock()
        images[key] = image
        lock.unlock()
    }
}
