import Foundation

struct PermissionQueue: Equatable, Sendable {
    private(set) var items: [PermissionRequest] = []

    var current: PermissionRequest? { items.first }
    var isEmpty: Bool { items.isEmpty }
    var count: Int { items.count }

    mutating func enqueue(_ request: PermissionRequest) {
        guard !items.contains(where: { $0.id == request.id }) else { return }
        items.append(request)
    }

    mutating func remove(id: String) {
        items.removeAll { $0.id == id }
    }

    mutating func removeAll() {
        items.removeAll()
    }

    mutating func restoreFront(_ request: PermissionRequest) {
        remove(id: request.id)
        items.insert(request, at: 0)
    }
}
