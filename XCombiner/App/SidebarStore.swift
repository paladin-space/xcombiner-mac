import Foundation
import Observation

@MainActor
@Observable
final class SidebarStore {
    var userName = ""
    var searchQuery = ""
    var focusSearch = false
    var groupingMode: GroupingMode = .project
    var needsYou: [SessionSummary] = []
    var chatGroups: [ChatGroup] = []
    var collapsedGroups: Set<String> = []
    var selectedSessionId: String?
    var visibleSessionIds: Set<String> = []

    var rows: [SidebarListRow] {
        SidebarListBuilder.rows(
            needsYou: needsYou,
            groups: chatGroups,
            collapsed: collapsedGroups,
            searchQuery: searchQuery,
            selectedSessionId: selectedSessionId,
            visibleSessionIds: visibleSessionIds
        )
    }
}
