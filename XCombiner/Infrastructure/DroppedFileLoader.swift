import AppKit
import Foundation
import UniformTypeIdentifiers

enum DroppedFileLoader {
    static let acceptedTypes: [UTType] = [.fileURL, .image, .png, .jpeg, .tiff, .gif, .webP]

    static func load(_ providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
        let selected = Array(providers.prefix(DroppedFiles.maxCount))
        guard !selected.isEmpty else {
            Task { @MainActor in completion([]) }
            return
        }
        let group = DispatchGroup()
        let lock = NSLock()
        var loaded = Array<URL?>(repeating: nil, count: selected.count)
        for (index, provider) in selected.enumerated() {
            group.enter()
            loadOne(provider) { url in
                lock.lock()
                loaded[index] = url
                lock.unlock()
                group.leave()
            }
        }
        group.notify(queue: .main) {
            let urls = loaded.compactMap { $0 }
            Task { @MainActor in
                completion(urls)
            }
        }
    }

    static func urls(from pasteboard: NSPasteboard) -> [URL] {
        if let items = pasteboard.readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true
        ]) as? [URL], !items.isEmpty {
            return Array(items.prefix(DroppedFiles.maxCount))
        }
        if let image = NSImage(pasteboard: pasteboard), let url = saveImage(image, name: "paste") {
            return [url]
        }
        return []
    }

    private static func loadOne(_ provider: NSItemProvider, completion: @escaping (URL?) -> Void) {
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                completion(url(from: item))
            }
            return
        }
        let imageTypes = [UTType.png, .jpeg, .tiff, .gif, .webP, .image]
        guard let type = imageTypes.first(where: { provider.hasItemConformingToTypeIdentifier($0.identifier) }) else {
            completion(nil)
            return
        }
        provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
            guard let data, let image = NSImage(data: data) else {
                completion(nil)
                return
            }
            completion(saveImage(image, name: "drop"))
        }
    }

    private static func url(from item: NSSecureCoding?) -> URL? {
        if let url = item as? URL {
            return url.isFileURL ? url.standardizedFileURL : nil
        }
        if let data = item as? Data {
            return URL(dataRepresentation: data, relativeTo: nil)?.standardizedFileURL
        }
        if let string = item as? String {
            if let url = URL(string: string), url.isFileURL {
                return url.standardizedFileURL
            }
            if string.hasPrefix("/") {
                return URL(fileURLWithPath: string).standardizedFileURL
            }
        }
        return nil
    }

    private static func saveImage(_ image: NSImage, name: String) -> URL? {
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else {
            return nil
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("XCombinerDrops", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("\(name)-\(UUID().uuidString).png")
            try png.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}
