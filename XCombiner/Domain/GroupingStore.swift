import Foundation

struct GroupingSnapshot: Codable, Equatable {
    var mode: GroupingMode
    var rules: [GroupingRule]
    var unmatched: UnmatchedPlacement
}

struct GroupingStore {
    private let defaults: UserDefaults
    private let key = "chatGrouping"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> GroupingSnapshot {
        guard let data = defaults.data(forKey: key),
              let snapshot = try? JSONDecoder().decode(GroupingSnapshot.self, from: data) else {
            return GroupingSnapshot(mode: .project, rules: [], unmatched: .project)
        }
        return snapshot
    }

    func save(_ snapshot: GroupingSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: key)
    }
}
