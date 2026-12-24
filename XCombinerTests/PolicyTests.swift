import Foundation
import Testing
@testable import XCombiner

struct PolicyTests {
    @Test func supportedCLIVersion() {
        #expect(CLIVersionPolicy.evaluate("2.1.357 (Claude Code)") == .supported)
    }

    @Test func rejectsOldCLI() {
        if case .unsupported = CLIVersionPolicy.evaluate("2.1.300") {
            return
        }
        Issue.record("Expected unsupported CLI")
    }

    @Test func warnsOnNewerPatch() {
        if case .warnNewerPatch = CLIVersionPolicy.evaluate("2.1.400") {
            return
        }
        Issue.record("Expected newer patch warning")
    }

    @Test func formatsBashAlwaysAllowRule() {
        let suggestions = PermissionRuleFormatter.describe(
            toolName: "Bash",
            input: ["command": "python3 -c print(1)"],
            suggestions: []
        )
        #expect(suggestions.first?.ruleText == "Bash(python3:*)")
    }

    @Test func encodesMultiSelectAnswers() {
        let encoded = QuestionAnswerFormatter.encode(selected: ["Red", "Blue"], other: "Green")
        #expect(encoded == "Red, Blue, Green")
    }

    @Test func blocksResumeWhenSessionIsExternal() {
        let agents = [ExternalAgent(sessionId: "abc", cwd: "/tmp", kind: "interactive", status: "idle", waitingFor: nil, pid: 12)]
        #expect(SessionResumeGuard.canResume(sessionId: "abc", agents: agents) == false)
        #expect(SessionResumeGuard.canResume(sessionId: "other", agents: agents) == true)
    }

    @Test func closesIdleSessionsAfterTimeout() {
        let start = Date(timeIntervalSince1970: 0)
        let later = Date(timeIntervalSince1970: 10 * 60)
        #expect(IdleTimeoutPolicy.shouldClose(lastActivity: start, now: later, timeoutMinutes: 10, status: .idle))
        #expect(!IdleTimeoutPolicy.shouldClose(lastActivity: start, now: later, timeoutMinutes: 10, status: .working))
    }

    @Test func locatesCLIWithoutPATH() {
        var locator = CLILocator()
        locator.homeDirectory = "/Users/example"
        locator.fileExists = { $0 == "/Users/example/.local/bin/claude" || $0 == "/usr/local/bin/claude" }
        #expect(locator.locate() == "/Users/example/.local/bin/claude")
        locator.fileExists = { $0 == "/usr/local/bin/claude" }
        #expect(locator.locate() == "/usr/local/bin/claude")
    }

    @Test func pagesHistoryByLoadedCount() {
        #expect(HistoryPaging.nextOffset(loadedCount: 40) == 40)
        #expect(HistoryPaging.hasMore(lastPageCount: 40))
        #expect(!HistoryPaging.hasMore(lastPageCount: 12))
        #expect(HistoryPaging.windowStart(scannedCount: 40) == 0)
        #expect(HistoryPaging.windowStart(scannedCount: 160) == 40)
        #expect(HistoryPaging.earlierOffset(currentStart: 40) == 0)
        #expect(HistoryPaging.earlierOffset(currentStart: 0) == 0)
    }

    @Test func queuesWhenWorkingLimitIsReached() {
        #expect(ConcurrentSessionQueue.canStart(workingCount: 4, limit: 5))
        #expect(!ConcurrentSessionQueue.canStart(workingCount: 5, limit: 5))
    }

    @Test func warnsBeforeMidChatModelSwitch() {
        #expect(ModelSwitchPolicy.needsWarning(chatHasTurns: true, currentModel: "haiku", nextModel: "sonnet"))
        #expect(!ModelSwitchPolicy.needsWarning(chatHasTurns: false, currentModel: "haiku", nextModel: "sonnet"))
        #expect(!ModelSwitchPolicy.needsWarning(chatHasTurns: true, currentModel: "haiku", nextModel: "haiku"))
    }

    @Test func neverCompactsAutomatically() {
        #expect(!CompactPolicy.isAutomatic())
        #expect(CompactPolicy.command == "/compact")
    }

    @Test func parsesAlwaysAllowRuleValue() {
        let parsed = PermissionRuleFormatter.ruleValue(
            from: PermissionSuggestion(ruleText: "Bash(python3:*)", destination: "session"),
            fallbackTool: "Bash"
        )
        #expect(parsed.toolName == "Bash")
        #expect(parsed.ruleContent == "python3:*")
    }

    @Test func keepsWaitingSessionsAlive() {
        let start = Date(timeIntervalSince1970: 0)
        let later = Date(timeIntervalSince1970: 10 * 60)
        #expect(!IdleTimeoutPolicy.shouldClose(lastActivity: start, now: later, timeoutMinutes: 10, status: .waiting))
    }

    @Test func trustsFoldersExplicitly() {
        let defaults = UserDefaults(suiteName: "xcombiner.tests.\(UUID().uuidString)")!
        let store = FolderTrustStore(defaults: defaults)
        let folder = URL(fileURLWithPath: "/tmp/slice-project")
        #expect(!store.isTrusted(folder))
        store.trust(folder)
        #expect(store.isTrusted(folder))
    }
}
