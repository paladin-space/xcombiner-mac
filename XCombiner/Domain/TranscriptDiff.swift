import Foundation

enum TranscriptPlan: Equatable {
    case none
    case update([Int])
    case splice(prefix: Int, removeCount: Int, insertCount: Int)
    case reset
}

enum TranscriptDiff {
    static func plan(from old: [TranscriptItem], to new: [TranscriptItem]) -> TranscriptPlan {
        if old == new { return .none }
        if old.map(\.id) == new.map(\.id) {
            return .update(changedIndexes(from: old, to: new))
        }
        let prefix = commonPrefix(old, new)
        let suffix = commonSuffix(old, new, prefix: prefix)
        let removeCount = old.count - prefix - suffix
        let insertCount = new.count - prefix - suffix
        if removeCount == 0, insertCount == 0 {
            return .update(changedIndexes(from: old, to: new))
        }
        if prefix + suffix > 0 || old.isEmpty || new.isEmpty {
            return .splice(prefix: prefix, removeCount: removeCount, insertCount: insertCount)
        }
        return .reset
    }

    static func changedIndexes(from old: [TranscriptItem], to new: [TranscriptItem]) -> [Int] {
        zip(old, new).enumerated().compactMap { index, pair in
            pair.0 == pair.1 ? nil : index
        }
    }

    private static func commonPrefix(_ old: [TranscriptItem], _ new: [TranscriptItem]) -> Int {
        var index = 0
        while index < old.count, index < new.count, old[index].id == new[index].id {
            index += 1
        }
        return index
    }

    private static func commonSuffix(_ old: [TranscriptItem], _ new: [TranscriptItem], prefix: Int) -> Int {
        var count = 0
        while count < old.count - prefix,
              count < new.count - prefix,
              old[old.count - 1 - count].id == new[new.count - 1 - count].id {
            count += 1
        }
        return count
    }
}

enum TranscriptFollowMode: Equatable {
    case followingBottom
    case readingHistory
}

enum TranscriptFollowPolicy {
    static let repinDistance: CGFloat = 24
    static let unpinDistance: CGFloat = 48

    static func distanceFromBottom(visibleMaxY: CGFloat, documentHeight: CGFloat) -> CGFloat {
        max(0, documentHeight - visibleMaxY)
    }

    static func mode(
        current: TranscriptFollowMode,
        distanceFromBottom: CGFloat,
        userScrolling: Bool
    ) -> TranscriptFollowMode {
        if distanceFromBottom <= repinDistance {
            return userScrolling || current == .followingBottom ? .followingBottom : current
        }
        if distanceFromBottom >= unpinDistance, userScrolling {
            return .readingHistory
        }
        return current
    }
}
