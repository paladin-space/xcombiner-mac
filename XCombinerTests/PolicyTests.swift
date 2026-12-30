import AppKit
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

    @Test func enrichesGUIPathWithHomebrewAndLocalBin() {
        let path = ProcessPath.enriched("/usr/bin:/bin:/usr/sbin:/sbin", home: "/Users/example")
        #expect(path.split(separator: ":").map(String.init).contains("/opt/homebrew/bin"))
        #expect(path.split(separator: ":").map(String.init).contains("/Users/example/.local/bin"))
        #expect(path.hasPrefix("/opt/homebrew/bin:"))
    }

    @Test func readsPathFromLoginShellOutput() {
        let output = """
        nvm loaded
        __XCOMBINER_PATH__/Users/example/Downloads/google-cloud-sdk/bin:/usr/bin
        """
        #expect(LoginShellPath.parse(output) == "/Users/example/Downloads/google-cloud-sdk/bin:/usr/bin")
        #expect(LoginShellPath.parse("no marker") == nil)
    }

    @Test func loginShellPathIncludesUserTools() {
        let path = LoginShellPath.resolve()
        #expect(path?.contains("/usr/bin") == true)
        let sdk = NSHomeDirectory() + "/Downloads/google-cloud-sdk/bin"
        if FileManager.default.isExecutableFile(atPath: sdk + "/gcloud") {
            #expect(path?.split(separator: ":").map(String.init).contains(sdk) == true)
        }
    }

    @Test func matchesSavedAlwaysAllowBashRules() {
        let request = PermissionRequest(
            id: "1",
            sessionKey: "chat",
            toolName: "Bash",
            detail: "python3 -c print(1)",
            inputJSON: #"{"command":"python3 -c print(1)"}"#,
            suggestions: [PermissionSuggestion(ruleText: "Bash(python3:*)", destination: "session")]
        )
        let rules = AlwaysAllowPolicy.rules(from: request)
        #expect(rules == [AlwaysAllowRule(toolName: "Bash", ruleContent: "python3:*")])
        #expect(AlwaysAllowPolicy.allows(request, rules: rules))
        let other = PermissionRequest(
            id: "2",
            sessionKey: "chat",
            toolName: "Bash",
            detail: "git status",
            inputJSON: #"{"command":"git status"}"#,
            suggestions: []
        )
        #expect(!AlwaysAllowPolicy.allows(other, rules: rules))
    }

    @Test func allowsConfiguredShellCommandsWithoutChaining() {
        let rules = [
            AllowedCommand.rule(from: "cd")!,
            AllowedCommand.rule(from: "grep")!,
        ]
        #expect(AlwaysAllowPolicy.allows(bashRequest("cd /tmp"), rules: rules))
        #expect(AlwaysAllowPolicy.allows(bashRequest("grep foo file.txt"), rules: rules))
        #expect(AlwaysAllowPolicy.allows(bashRequest("cd /tmp && grep foo file.txt"), rules: rules))
        #expect(!AlwaysAllowPolicy.allows(bashRequest("cd /tmp && rm -rf /tmp/x"), rules: rules))
        #expect(!AlwaysAllowPolicy.allows(bashRequest("grep foo file.txt; rm file.txt"), rules: rules))
        #expect(!AlwaysAllowPolicy.allows(bashRequest("echo $(rm file.txt)"), rules: rules))
        #expect(AllowedCommand.rule(from: "grep; rm") == nil)
        #expect(AllowedCommand.normalized("Bash(git status:*)") == "git status")
    }

    @Test func persistsAlwaysAllowRules() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("always-allow-\(UUID().uuidString).json")
        let store = AlwaysAllowStore(url: url)
        store.add([AlwaysAllowRule(toolName: "Bash", ruleContent: "gh:*")])
        #expect(AlwaysAllowStore(url: url).rules() == [AlwaysAllowRule(toolName: "Bash", ruleContent: "gh:*")])
        store.remove(AlwaysAllowRule(toolName: "Bash", ruleContent: "gh:*"))
        #expect(store.rules().isEmpty)
        try? FileManager.default.removeItem(at: url)
    }

    @Test func prefersBundledNode() {
        var locator = NodeLocator()
        locator.bundledNodePath = "/App/XCombiner.app/Contents/MacOS/node"
        locator.fileExists = { $0 == "/App/XCombiner.app/Contents/MacOS/node" || $0 == "/opt/homebrew/bin/node" }
        #expect(locator.locate() == "/App/XCombiner.app/Contents/MacOS/node")
        locator.fileExists = { $0 == "/opt/homebrew/bin/node" }
        #expect(locator.locate() == "/opt/homebrew/bin/node")
    }

    @Test func pagesHistoryByLoadedCount() {
        #expect(HistoryPaging.nextOffset(loadedCount: 40) == 40)
        #expect(HistoryPaging.hasMore(lastPageCount: 40))
        #expect(!HistoryPaging.hasMore(lastPageCount: 12))
        #expect(HistoryPaging.initialWindowSize == 120)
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

    @Test func searchesChatsByTitleOrProject() {
        let session = SessionSummary(
            sessionId: "1",
            title: "Fix login",
            cwd: "/tmp/slice",
            gitBranch: "main",
            lastModified: Date(),
            status: .idle,
            isExternal: false,
            waitingFor: nil
        )
        #expect(SessionSearch.matches(session, query: "login", projectName: "Slice"))
        #expect(SessionSearch.matches(session, query: "slice", projectName: "Slice"))
        #expect(!SessionSearch.matches(session, query: "notes", projectName: "Slice"))
        #expect(SessionSearch.matches(session, query: "  ", projectName: "Slice"))
    }

    @Test func jumpsToTheNextWaitingChat() {
        let waiting = [
            SessionSummary(sessionId: "a", title: "A", cwd: "/tmp", gitBranch: nil, lastModified: Date(), status: .waiting, isExternal: false, waitingFor: "permission"),
            SessionSummary(sessionId: "b", title: "B", cwd: "/tmp", gitBranch: nil, lastModified: Date(), status: .idle, isExternal: false, waitingFor: nil),
            SessionSummary(sessionId: "c", title: "C", cwd: "/tmp", gitBranch: nil, lastModified: Date(), status: .waiting, isExternal: true, waitingFor: "permission prompt"),
        ]
        #expect(NeedsYouNavigation.nextSessionId(after: nil, in: waiting) == "a")
        #expect(NeedsYouNavigation.nextSessionId(after: "a", in: waiting) == "c")
        #expect(NeedsYouNavigation.nextSessionId(after: "c", in: waiting) == "a")
        #expect(NeedsYouNavigation.reason(toolName: "AskUserQuestion") == "answer")
        #expect(NeedsYouNavigation.reason(toolName: "ExitPlanMode") == "plan approval")
    }

    @Test func clampsRightPanelWidth() {
        #expect(RightPanelLayout.clamped(240, available: 1100, leftWidth: 288) == 370)
        #expect(RightPanelLayout.clamped(500, available: 1100, leftWidth: 288) == 492)
        #expect(RightPanelLayout.clamped(800, available: 1600, leftWidth: 288) == 640)
    }

    @Test func buildsActionNotificationsForWaitingChats() {
        let sessions = [
            SessionSummary(sessionId: "a", title: "Fix login", cwd: "/tmp", gitBranch: nil, lastModified: Date(), status: .waiting, isExternal: false, waitingFor: "permission"),
            SessionSummary(sessionId: "b", title: "Idle chat", cwd: "/tmp", gitBranch: nil, lastModified: Date(), status: .idle, isExternal: false, waitingFor: nil),
            SessionSummary(sessionId: "c", title: "Plan chat", cwd: "/tmp", gitBranch: nil, lastModified: Date(), status: .waiting, isExternal: false, waitingFor: "plan approval"),
        ]
        let items = ActionNotificationPolicy.items(sessions: sessions, awaitingContinueIds: ["b"])
        #expect(items.map(\.sessionId) == ["a", "c", "b"])
        #expect(ActionNotificationPolicy.body(reason: "answer") == "This chat needs your answer.")
        #expect(ActionNotificationPolicy.shouldNotify(enabled: true, appActive: true, selectedSessionId: "a", sessionId: "a") == false)
        #expect(ActionNotificationPolicy.shouldNotify(enabled: true, appActive: false, selectedSessionId: "a", sessionId: "a"))
        #expect(ActionNotificationPolicy.shouldNotify(enabled: false, appActive: false, selectedSessionId: nil, sessionId: "a") == false)
        #expect(ActionNotificationPolicy.shouldPost(alreadyPosted: false, shouldNotify: false) == false)
        #expect(ActionNotificationPolicy.shouldPost(alreadyPosted: false, shouldNotify: true))
        if case .allowOnce = ActionNotificationPolicy.decision(for: "allow") {
        } else {
            Issue.record("Expected Allow to map to allow once")
        }
        if case .deny = ActionNotificationPolicy.decision(for: "deny") {
        } else {
            Issue.record("Expected Don't Allow to map to deny")
        }
        if case .alwaysAllow = ActionNotificationPolicy.decision(for: "remember") {
        } else {
            Issue.record("Expected Remember to map to always allow")
        }
        #expect(ActionNotificationPolicy.categoryIdentifier(reason: "permission") == "permission")
        #expect(ActionNotificationPolicy.categoryIdentifier(reason: "answer") == nil)
        #expect(ActionNotificationPolicy.body(reason: "permission", detail: "Bash wants to run git status") == "Bash wants to run git status")
    }

    @Test func includesLiveWaitingChatsMissingFromTheSessionList() {
        let live = ActionNotificationItem(
            sessionId: "new-1",
            title: "New chat",
            reason: "permission",
            requestId: "req-1",
            detail: "Write src/main.swift",
            toolName: "Write"
        )
        let items = ActionNotificationPolicy.items(sessions: [], awaitingContinueIds: [], liveWaiting: [live])
        #expect(items == [live])
    }

    @Test func coalescesStreamChunks() {
        let pending = StreamCoalescer.append("world", onto: StreamCoalescer.append("hello ", onto: ""))
        let flushed = StreamCoalescer.flush(liveText: "", pending: pending)
        #expect(flushed.liveText == "hello world")
        #expect(flushed.pending.isEmpty)
    }

    @Test func groupsChatsByFirstMatchingRule() {
        let folders = [URL(fileURLWithPath: "/tmp/api-service"), URL(fileURLWithPath: "/tmp/website")]
        let sessions = [
            SessionSummary(sessionId: "1", title: "Fix login timeout", cwd: "/tmp/api-service", gitBranch: "fix/login", lastModified: Date(), status: .idle, isExternal: false, waitingFor: nil),
            SessionSummary(sessionId: "2", title: "Release notes", cwd: "/tmp/website", gitBranch: "docs/release", lastModified: Date(), status: .working, isExternal: false, waitingFor: nil),
            SessionSummary(sessionId: "3", title: "Waiting chat", cwd: "/tmp/website", gitBranch: "main", lastModified: Date(), status: .waiting, isExternal: false, waitingFor: "permission"),
            SessionSummary(sessionId: "4", title: "Other work", cwd: "/tmp/website", gitBranch: "main", lastModified: Date(), status: .idle, isExternal: false, waitingFor: nil),
        ]
        let rules = [
            GroupingRule(field: .branch, op: .startsWith, value: "fix/", group: "Bugs"),
            GroupingRule(field: .title, op: .contains, value: "release", group: "Release"),
        ]
        let groups = ChatGrouping.groups(sessions: sessions, folders: folders, mode: .rules, rules: rules, unmatched: .other)
        #expect(groups.map(\.name) == ["Bugs", "Release", "Other"])
        #expect(groups[0].sessions.map(\.sessionId) == ["1"])
        #expect(groups[1].sessions.map(\.sessionId) == ["2"])
        #expect(groups[2].sessions.map(\.sessionId) == ["4"])
    }

    @Test func groupsUnmatchedChatsByProject() {
        let folders = [URL(fileURLWithPath: "/tmp/website")]
        let sessions = [
            SessionSummary(sessionId: "4", title: "Other work", cwd: "/tmp/website", gitBranch: "main", lastModified: Date(), status: .idle, isExternal: false, waitingFor: nil),
        ]
        let groups = ChatGrouping.groups(sessions: sessions, folders: folders, mode: .rules, rules: [], unmatched: .project)
        #expect(groups.map(\.name) == ["website"])
    }

    @Test func groupsChatsByStatusAndSkipsWaiting() {
        let folders = [URL(fileURLWithPath: "/tmp/website")]
        let sessions = [
            SessionSummary(sessionId: "1", title: "Working chat", cwd: "/tmp/website", gitBranch: "main", lastModified: Date(), status: .working, isExternal: false, waitingFor: nil),
            SessionSummary(sessionId: "2", title: "Idle chat", cwd: "/tmp/website", gitBranch: "main", lastModified: Date(), status: .idle, isExternal: false, waitingFor: nil),
            SessionSummary(sessionId: "3", title: "Waiting chat", cwd: "/tmp/website", gitBranch: "main", lastModified: Date(), status: .waiting, isExternal: false, waitingFor: "permission"),
        ]
        let groups = ChatGrouping.groups(sessions: sessions, folders: folders, mode: .status, rules: [], unmatched: .project)
        #expect(groups.map(\.name) == ["Working", "Done"])
        #expect(groups[0].sessions.map(\.sessionId) == ["1"])
        #expect(groups[1].sessions.map(\.sessionId) == ["2"])
    }

    @Test func matchesFolderRulesByProjectName() {
        let session = SessionSummary(sessionId: "1", title: "Fix login", cwd: "/tmp/api-service", gitBranch: "main", lastModified: Date(), status: .idle, isExternal: false, waitingFor: nil)
        let match = GroupingRule(field: .folder, op: .equals, value: "API-Service", group: "Backend")
        let empty = GroupingRule(field: .folder, op: .equals, value: "  ", group: "Backend")
        #expect(ChatGrouping.matches(match, session: session, projectName: "api-service"))
        #expect(!ChatGrouping.matches(empty, session: session, projectName: "api-service"))
    }

    @Test func hidesServiceMessagesAndKeepsUserCommands() {
        let messages = [
            ChatMessage(id: "1", role: "user", text: "<command-name>/context</command-name>\n<command-message>context</command-message>", cards: []),
            ChatMessage(id: "2", role: "assistant", text: "", cards: []),
            ChatMessage(id: "3", role: "user", text: "", cards: [ChatCard(kind: .result, title: "Result", detail: "slice-permission")]),
            ChatMessage(id: "4", role: "assistant", text: "You picked **Red**.\n<system-reminder>ignore this</system-reminder>", cards: [
                ChatCard(kind: .tool, title: "Bash", detail: "python3 -V"),
            ]),
        ]
        let visible = TranscriptFilter.visibleMessages(from: messages)
        #expect(visible.map(\.id) == ["1", "4"])
        #expect(visible[0].text == "/context")
        #expect(visible[1].text == "You picked **Red**.")
        #expect(visible[1].cards.map(\.title) == ["Bash"])
    }

    @Test func splitsFencedCodeFromProse() {
        let blocks = MarkdownBlocks.parse("Hello **there**\n```swift\nprint(1)\n```\nDone")
        #expect(blocks == [.paragraph("Hello **there**"), .code(language: "swift", text: "print(1)"), .paragraph("Done")])
    }

    @Test @MainActor func codeBlockUsesInsetBackground() {
        let rendered = MessageAttributedText.make("```\nprint(1)\n```")
        let style = rendered.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        let block = style?.textBlocks.first
        #expect(block?.backgroundColor == NSColor(Theme.codeBlock))
        #expect(rendered.attribute(.backgroundColor, at: 0, effectiveRange: nil) == nil)
    }

    @Test func keepsPipeParagraphsSeparateFromTables() {
        #expect(MarkdownBlocks.parse("Use foo | bar\nand then") == [
            .paragraph("Use foo | bar and then"),
        ])
        let blocks = MarkdownBlocks.parse("""
        Intro
        Name | Count
        --- | ---
        pretax | 12
        """)
        #expect(blocks == [
            .paragraph("Intro"),
            .table(MarkdownTable(
                headers: ["Name", "Count"],
                alignments: [.leading, .leading],
                rows: [["pretax", "12"]]
            )),
        ])
    }

    @Test func parsesMarkdownTables() {
        let source = """
        | Name | Count | Ready |
        | :--- | ---: | :---: |
        | pretax | 12 | yes |
        | payroll | 3 | no |
        """
        let blocks = MarkdownBlocks.parse(source)
        #expect(blocks == [
            .table(MarkdownTable(
                headers: ["Name", "Count", "Ready"],
                alignments: [.leading, .trailing, .center],
                rows: [
                    ["pretax", "12", "yes"],
                    ["payroll", "3", "no"],
                ]
            )),
        ])
    }

    @Test @MainActor func tableHeightFitsLaidOutMarkdown() {
        let text = """
        | Name | Count |
        | --- | --- |
        | pretax | 12 |
        | payroll with a longer label | 3 |
        """
        let width: CGFloat = 420
        let measured = MessageAttributedText.height(text, width: width)
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 10))
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        textView.textStorage?.setAttributedString(MessageAttributedText.make(text))
        if let container = textView.textContainer {
            textView.layoutManager?.ensureLayout(for: container)
            let used = textView.layoutManager?.usedRect(for: container).height ?? 0
            #expect(measured + 0.5 >= used)
        }
        #expect(measured > 60)
    }

    @Test func parsesHeadingsListsAndQuotes() {
        let source = """
        ## Що змінилося
        Коли demographics-файл має рядки:
        - його наявний FileJob стає rejected;
        - адміни отримують лист.

        ## Текст листа
        > We opened the file.
        >
        > Check that the file follows Forma's format.
        """
        let blocks = MarkdownBlocks.parse(source)
        #expect(blocks == [
            .heading(level: 2, text: "Що змінилося"),
            .paragraph("Коли demographics-файл має рядки:"),
            .list([
                MarkdownListItem(text: "його наявний FileJob стає rejected;", depth: 0, ordered: false, ordinal: 0, checked: nil),
                MarkdownListItem(text: "адміни отримують лист.", depth: 0, ordered: false, ordinal: 0, checked: nil),
            ]),
            .heading(level: 2, text: "Текст листа"),
            .quote([
                "We opened the file.",
                "Check that the file follows Forma's format.",
            ]),
        ])
    }

    @Test func indexesEditedFilesFromCards() {
        let messages = [
            ChatMessage(id: "1", role: "assistant", text: "", cards: [
                ChatCard(kind: .edit, title: "Edit", detail: "/tmp/TabStore.swift"),
                ChatCard(kind: .tool, title: "Bash", detail: "swift test"),
                ChatCard(kind: .edit, title: "Write", detail: "/tmp/TabStore.swift"),
            ]),
        ]
        let files = SessionFileIndex.changedFiles(in: messages)
        #expect(files.map(\.name) == ["TabStore.swift"])
    }

    @Test @MainActor func messageCellDoesNotClipAssistantText() {
        let text = """
        ## Що змінилося
        Коли demographics-файл має рядки, але жодного придатного запису:
        - його наявний FileJob стає rejected із причиною, тож ISP показує Failed.
        - адміни отримують лист, якщо в компанії ввімкнені сповіщення.
        """
        let width: CGFloat = 720
        let row = TranscriptItem.assistantText(id: "clip", text: text, header: TranscriptTurnHeader(timestamp: nil))
        let height = MessageMetrics.height(for: row, width: width)
        let cell = MessageTableCell(frame: NSRect(x: 0, y: 0, width: width, height: height))
        cell.configure(
            row: row,
            width: width,
            animateAppearance: false,
            onLoadEarlier: {},
            onToggleGroup: { _ in },
            onToggleCall: { _ in },
            onTogglePaste: { _ in }
        )
        cell.layoutSubtreeIfNeeded()
        let textView = cell.subviews.compactMap { $0 as? NSTextView }.first
        #expect(textView != nil)
        if let textView, let container = textView.textContainer {
            textView.layoutManager?.ensureLayout(for: container)
            let used = textView.layoutManager?.usedRect(for: container).height ?? 0
            #expect(textView.frame.height + 0.5 >= used)
            #expect(textView.frame.maxY <= cell.bounds.height + 0.5)
        }
        let name = cell.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue == "Claude" }
        #expect(name != nil)
        if let name, let textView {
            #expect(abs(name.frame.minX - textView.frame.minX) < 0.5)
        }
    }

    @Test @MainActor func assistantToolAndDiffShareLeadingEdge() {
        let width: CGFloat = 720
        let tool = TranscriptItem.toolCall(
            id: "tool",
            card: ChatCard(kind: .tool, title: "Bash", detail: "swift test", input: #"{"command":"swift test"}"#),
            label: "swift test",
            header: TranscriptTurnHeader(timestamp: nil)
        )
        let editCard = ChatCard(
            kind: .edit,
            title: "Edit",
            detail: "App.swift",
            input: #"{"file_path":"App.swift","old_string":"a","new_string":"b"}"#,
            filePath: "App.swift"
        )
        let edit = TranscriptItem.edit(id: "edit", card: editCard, path: "App.swift", counts: "+1 −1", header: nil)
        let answer = TranscriptItem.assistantText(id: "answer", text: "Done.", header: nil)

        func leadingX(for row: TranscriptItem, previous: TranscriptItem?) -> CGFloat? {
            let height = MessageMetrics.height(for: row, width: width, previous: previous)
            let cell = MessageTableCell(frame: NSRect(x: 0, y: 0, width: width, height: height))
            cell.configure(
                row: row,
                previous: previous,
                width: width,
                animateAppearance: false,
                onLoadEarlier: {},
                onToggleGroup: { _ in },
                onToggleCall: { _ in },
                onTogglePaste: { _ in }
            )
            cell.layoutSubtreeIfNeeded()
            switch row {
            case .toolCall:
                return cell.subviews.compactMap { $0 as? NSImageView }.first?.frame.minX
            case .edit:
                return cell.subviews.compactMap { $0 as? DiffCardView }.first?.frame.minX
            default:
                return cell.subviews.compactMap { $0 as? NSTextView }.first?.frame.minX
            }
        }

        let toolX = leadingX(for: tool, previous: nil)
        let editX = leadingX(for: edit, previous: tool)
        let answerX = leadingX(for: answer, previous: edit)
        #expect(toolX != nil && editX != nil && answerX != nil)
        if let toolX, let editX, let answerX {
            #expect(abs(toolX - editX) < 0.5)
            #expect(abs(editX - answerX) < 0.5)
        }

        let stackedTool = TranscriptItem.toolCall(
            id: "tool-2",
            card: ChatCard(kind: .tool, title: "Bash", detail: "swift test", input: #"{"command":"swift test"}"#),
            label: "swift test",
            header: nil
        )
        let toolThenTool = MessageMetrics.height(for: stackedTool, width: width, previous: tool)
        #expect(toolThenTool == MessageLayout.toolRowSpacing + MessageLayout.toolRowHeight)
        let toolThenEdit = MessageMetrics.height(for: edit, width: width, previous: tool)
        #expect(toolThenEdit >= MessageLayout.toolToDiffSpacing + MessageLayout.diffHeaderHeight)
        let editThenAnswer = MessageMetrics.height(for: answer, width: width, previous: edit)
        let answerAlone = MessageMetrics.height(for: answer, width: width)
        #expect(editThenAnswer == answerAlone - MessageLayout.verticalPadding + MessageLayout.groupToAnswerSpacing)
    }

    @Test @MainActor func measuredHeightFitsLaidOutMarkdown() {
        let text = """
        ## Що змінилося
        Коли demographics-файл має рядки, але жодного придатного запису:
        - його наявний FileJob стає rejected із причиною, тож ISP показує Failed.
        - адміни отримують лист, якщо в компанії ввімкнені сповіщення.

        ## Текст листа
        > We opened the file, but found no records we could use.
        """
        let width: CGFloat = 420
        let measured = MessageAttributedText.height(text, width: width)
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 10))
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        textView.textStorage?.setAttributedString(MessageAttributedText.make(text))
        if let container = textView.textContainer {
            textView.layoutManager?.ensureLayout(for: container)
            let used = textView.layoutManager?.usedRect(for: container).height ?? 0
            #expect(measured + 0.5 >= used)
        }
        #expect(measured > 80)
    }

    @Test @MainActor func measuresTallerRowsForLongerMessages() {
        let shortHeight = MessageMetrics.height(
            for: .assistantText(id: "short", text: "Hi", header: TranscriptTurnHeader(timestamp: nil)),
            width: 640
        )
        let longHeight = MessageMetrics.height(
            for: .assistantText(
                id: "long",
                text: String(repeating: "Long wrapping message text. ", count: 40),
                header: TranscriptTurnHeader(timestamp: nil)
            ),
            width: 640
        )
        #expect(shortHeight > 24)
        #expect(shortHeight < 200)
        #expect(longHeight > shortHeight + 40)
        #expect(longHeight < 2_000)
    }

    @Test func buildsStableSidebarRows() {
        let session = SessionSummary(sessionId: "1", title: "Fix login", cwd: "/tmp/api", gitBranch: "main", lastModified: Date(), status: .idle, isExternal: false, waitingFor: nil)
        let rows = SidebarListBuilder.rows(
            needsYou: [],
            groups: [ChatGroup(name: "api", sessions: [session])],
            collapsed: [],
            searchQuery: "",
            selectedSessionId: "1"
        )
        #expect(rows.map(\.id) == ["group-api", "chat-1"])
    }

    @Test func plansIncrementalTranscriptUpdates() {
        let first = TranscriptItem.user(id: "1", text: "Hi")
        let second = TranscriptItem.user(id: "2", text: "Next")
        #expect(TranscriptDiff.plan(from: [first], to: [first, second]) == .splice(prefix: 1, removeCount: 0, insertCount: 1))
        #expect(TranscriptDiff.plan(from: [first, second], to: [first]) == .splice(prefix: 1, removeCount: 1, insertCount: 0))
        #expect(TranscriptDiff.plan(from: [first], to: [.user(id: "1", text: "Hi there")]) == .update([0]))
        #expect(TranscriptFollowPolicy.mode(current: .followingBottom, distanceFromBottom: 80, userScrolling: true) == .readingHistory)
        #expect(TranscriptFollowPolicy.mode(current: .readingHistory, distanceFromBottom: 10, userScrolling: true) == .followingBottom)
        #expect(TranscriptFollowPolicy.mode(current: .readingHistory, distanceFromBottom: 36, userScrolling: true) == .readingHistory)
    }

    @Test func buildsVirtualTranscriptRows() {
        let rows = TranscriptGrouping.build(
            messages: [ChatMessage(id: "1", role: "user", text: "Hi", cards: [])],
            liveText: "Hello",
            canLoadEarlier: true,
            isWorking: true,
            turnStartedAt: Date(),
            style: .compact,
            projectPath: "/tmp/project",
            expandedGroups: [],
            expandedCalls: [],
            expandedPastes: []
        )
        #expect(rows.map(\.id) == ["load-earlier", "1", "live-text", "live"])
    }

    @Test func groupsConsecutiveToolsAndKeepsEditsVisible() {
        let messages = [
            ChatMessage(id: "u", role: "user", text: "Go", cards: []),
            ChatMessage(id: "a1", role: "assistant", text: "", cards: [
                ChatCard(kind: .tool, title: "Bash", detail: "swift test", toolUseId: "t1", input: #"{"description":"Run tests","command":"swift test"}"#),
                ChatCard(kind: .tool, title: "Read", detail: "/tmp/project/App.swift", toolUseId: "t2", input: #"{"file_path":"/tmp/project/App.swift"}"#, filePath: "/tmp/project/App.swift"),
            ]),
            ChatMessage(id: "a2", role: "assistant", text: "", cards: [
                ChatCard(kind: .edit, title: "Edit", detail: "/tmp/project/App.swift", toolUseId: "t3", filePath: "/tmp/project/App.swift", additions: 2, deletions: 1),
            ]),
            ChatMessage(id: "a3", role: "assistant", text: "Done", cards: []),
        ]
        let rows = TranscriptGrouping.build(
            messages: messages,
            liveText: "",
            canLoadEarlier: false,
            isWorking: false,
            turnStartedAt: nil,
            style: .compact,
            projectPath: "/tmp/project",
            expandedGroups: [],
            expandedCalls: [],
            expandedPastes: []
        )
        #expect(rows.contains { if case .toolGroup(_, let summary, _, _) = $0 { return summary == "Ran 1 command, used 1 tool" } else { return false } })
        #expect(rows.contains { if case .edit(_, _, let path, let counts, _) = $0 { return path == "App.swift" && counts == "+2 −1" } else { return false } })
        #expect(ToolPresentation.label(for: messages[1].cards[0], projectPath: "/tmp/project") == "swift test")
        #expect(rows.contains { if case .assistantText(_, let text, _) = $0 { return text == "Done" } else { return false } })
    }

    @Test func labelsMcpToolsAndStripsPastedContent() {
        #expect(ToolPresentation.mcpLabel("mcp__claude_ai_Slack__slack_read_thread") == "Slack: read thread")
        let split = PastedContent.split("Hello\n<pasted_content id=\"1\">secret notes</pasted_content>")
        #expect(split.visible == "Hello")
        #expect(split.pastes.map(\.text) == ["secret notes"])
        let rows = TranscriptGrouping.build(
            messages: [ChatMessage(id: "u", role: "user", text: "Look\n<pasted_content id=\"9\">pasted body</pasted_content>", cards: [])],
            liveText: "",
            canLoadEarlier: false,
            isWorking: false,
            turnStartedAt: nil,
            style: .compact,
            projectPath: "",
            expandedGroups: [],
            expandedCalls: [],
            expandedPastes: []
        )
        #expect(rows.contains { if case .user(_, let text) = $0 { return text == "Look" } else { return false } })
        #expect(rows.contains { if case .paste(_, let text, let expanded) = $0 { return text == "pasted body" && !expanded } else { return false } })
        #expect(!rows.contains { if case .user(_, let text) = $0 { return text.contains("pasted_content") } else { return false } })
    }

    @Test func hidesInternalToolsFromSummaryAndKeepsErrorsVisible() {
        let cards = [
            ChatCard(kind: .tool, title: "ToolSearch", detail: "query", toolUseId: "i1"),
            ChatCard(kind: .tool, title: "Bash", detail: "ls", toolUseId: "b1", input: #"{"command":"ls"}"#),
            ChatCard(kind: .tool, title: "Read", detail: "a", toolUseId: "e1", output: "boom", isError: true),
        ]
        #expect(ToolPresentation.summary(for: cards) == "Ran 1 command")
        let rows = TranscriptGrouping.build(
            messages: [ChatMessage(id: "a", role: "assistant", text: "", cards: cards)],
            liveText: "",
            canLoadEarlier: false,
            isWorking: false,
            turnStartedAt: nil,
            style: .compact,
            projectPath: "",
            expandedGroups: ["group-i1-b1"],
            expandedCalls: [],
            expandedPastes: []
        )
        #expect(rows.contains { if case .failure = $0 { return true } else { return false } })
        #expect(rows.contains { if case .toolCall(_, let card, _, _) = $0 { return card.title == "ToolSearch" } else { return false } })
        #expect(ToolPresentation.label(for: cards[1], projectPath: "") == "ls")
    }

    @Test @MainActor func wrapsLongTextToNarrowWidths() {
        let text = String(repeating: "supercalifragilistic ", count: 20)
        let wide = MessageMetrics.height(for: .assistantText(id: "w", text: text, header: nil), width: 640)
        let narrow = MessageMetrics.height(for: .assistantText(id: "n", text: text, header: nil), width: 280)
        #expect(narrow > wide)
    }

    @Test func keepsPermissionRequestsInOrder() {
        var queue = PermissionQueue()
        let first = PermissionRequest(id: "1", sessionKey: "s", toolName: "Bash", detail: "ls", inputJSON: "{}", suggestions: [])
        let second = PermissionRequest(id: "2", sessionKey: "s", toolName: "Read", detail: "a.swift", inputJSON: "{}", suggestions: [])
        queue.enqueue(first)
        queue.enqueue(second)
        queue.enqueue(first)
        #expect(queue.current?.id == "1")
        #expect(queue.count == 2)
        queue.remove(id: "1")
        #expect(queue.current?.id == "2")
        queue.restoreFront(first)
        #expect(queue.items.map(\.id) == ["1", "2"])
    }

    @Test @MainActor func listItemsUseBodyLineHeight() {
        let rendered = MessageAttributedText.make("- перший пункт списку\n- другий пункт списку")
        let style = rendered.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        #expect(style?.minimumLineHeight == MessageLayout.bodyLineHeight)
        let wrapped = MessageAttributedText.height(
            "- " + String(repeating: "довгий пункт списку ", count: 12),
            width: 220
        )
        let single = MessageAttributedText.height("- короткий пункт", width: 220)
        #expect(wrapped >= single + MessageLayout.bodyLineHeight)
    }

    @Test func slashPaletteOpensOnlyWhileTypingACommand() {
        #expect(SlashPalette.isTypingCommand("/"))
        #expect(SlashPalette.isTypingCommand("/comp"))
        #expect(!SlashPalette.isTypingCommand("/compact now"))
        #expect(!SlashPalette.isTypingCommand("hello"))
        #expect(!SlashPalette.isTypingCommand("/line\nbreak"))
        #expect(SlashPalette.query(from: "/CoMp") == "comp")
    }

    @Test func slashPaletteFiltersCommandsAndInsertsTheName() {
        let catalog = SessionCatalog(
            commands: [
                CatalogCommand(name: "compact", description: "Compact the chat", argumentHint: "", aliases: [], builtin: true),
                CatalogCommand(name: "review", description: "Review a pull request", argumentHint: "<pr>", aliases: ["pr"], builtin: false),
            ],
            tools: [
                CatalogTool(name: "Read", description: "Read a file", server: ""),
                CatalogTool(name: "search", description: "Search docs", server: "docs"),
            ],
            servers: [
                CatalogMCPServer(
                    name: "docs",
                    status: "connected",
                    source: "plugin",
                    tools: [CatalogTool(name: "search", description: "Search docs", server: "docs")]
                ),
            ],
            plugins: [CatalogPlugin(name: "docs-plugin", version: "1.2.0")]
        )
        #expect(SlashPalette.commands(in: catalog, query: "pr").map(\.name) == ["review"])
        #expect(SlashPalette.tools(in: catalog, query: "docs").map(\.name) == ["search"])
        #expect(SlashPalette.plugins(in: catalog, query: "1.2").map(\.name) == ["docs-plugin"])
        #expect(SlashPalette.insertedDraft(for: catalog.commands[0]) == "/compact ")
        #expect(SlashPalette.movedSelection(0, delta: -1, count: 3) == 2)
        #expect(SlashPalette.items(tab: .commands, catalog: catalog, query: "comp").map(\.id) == ["command-compact"])
    }

    @Test @MainActor func shortUserMessageBubbleHugsTheText() {
        let rowWidth: CGFloat = 900
        let short = MessageMetrics.userBubble(text: "давай роби коміт і пуш", width: rowWidth)
        let maxBubble = MessageLayout.userTextWidth(for: rowWidth) + MessageLayout.userBubbleInsetX * 2
        #expect(short.bubbleWidth < maxBubble - 80)
        #expect(short.bubbleWidth > 80)

        let long = MessageMetrics.userBubble(
            text: String(repeating: "довге повідомлення ", count: 40),
            width: rowWidth
        )
        #expect(long.bubbleWidth <= maxBubble + 0.5)
        #expect(long.bubbleWidth > maxBubble - 48)
        #expect(long.textHeight > short.textHeight)
    }

    @Test func slashPaletteRanksNameMatchesAndHighlightsThem() {
        let catalog = SessionCatalog(
            commands: [
                CatalogCommand(name: "review", description: "Compact notes", argumentHint: "", aliases: [], builtin: false),
                CatalogCommand(name: "compact", description: "Compact the chat", argumentHint: "", aliases: [], builtin: true),
                CatalogCommand(name: "cost", description: "Show cost", argumentHint: "", aliases: ["usage"], builtin: true),
            ],
            tools: [],
            servers: [],
            plugins: []
        )
        #expect(SlashPalette.commands(in: catalog, query: "co").map(\.name) == ["compact", "cost", "review"])
        let ranges = SlashPalette.highlightRanges(in: "/compact", query: "comp")
        #expect(ranges == [NSRange(location: 1, length: 4)])
    }

    @Test func parsesModelCatalogFromHelperPayload() {
        let models = SDKAgentClient.parseModels([
            "models": [
                [
                    "value": "haiku",
                    "resolvedModel": "claude-haiku-5-5",
                    "displayName": "Haiku 5.5",
                    "description": "Fastest for quick answers",
                    "overflow": false,
                ],
                [
                    "value": "claude-opus-5",
                    "resolvedModel": "claude-opus-5",
                    "displayName": "Opus 5",
                    "description": "For complex work and everyday tasks",
                    "overflow": true,
                ],
                ["displayName": "Broken"],
            ],
        ])
        #expect(models.map(\.value) == ["haiku", "claude-opus-5"])
        #expect(models.first?.description == "Fastest for quick answers")
        #expect(ModelCatalog.primary(in: models).map(\.value) == ["haiku"])
        #expect(ModelCatalog.overflow(in: models).map(\.value) == ["claude-opus-5"])
        #expect(models[0].matches("claude-haiku-5-5"))
        #expect(ModelCatalog.displayName(for: "haiku", in: models) == "Haiku 5.5")
        #expect(ModelCatalog.models(from: []) == ModelCatalog.fallback)
    }

    @Test func parsesSessionCatalogFromHelperPayload() {
        let catalog = SDKAgentClient.parseCatalog([
            "commands": [[
                "name": "compact",
                "description": "Compact the chat",
                "argumentHint": "",
                "aliases": ["cmp"],
                "builtin": true,
            ]],
            "tools": [["name": "Read", "description": "", "server": ""]],
            "servers": [[
                "name": "docs",
                "status": "connected",
                "source": "plugin",
                "tools": [["name": "search", "description": "Search docs"]],
            ]],
            "plugins": [["name": "docs-plugin", "version": "1.2.0"]],
        ])
        #expect(catalog.commands.first?.aliases == ["cmp"])
        #expect(catalog.tools.first?.name == "Read")
        #expect(catalog.servers.first?.tools.first?.server == "docs")
        #expect(catalog.plugins.first?.version == "1.2.0")
    }

    @Test func trustsFoldersExplicitly() {
        let defaults = UserDefaults(suiteName: "xcombiner.tests.\(UUID().uuidString)")!
        let store = FolderTrustStore(defaults: defaults)
        let folder = URL(fileURLWithPath: "/tmp/slice-project")
        #expect(!store.isTrusted(folder))
        store.trust(folder)
        #expect(store.isTrusted(folder))
    }

    private func bashRequest(_ command: String) -> PermissionRequest {
        PermissionRequest(
            id: command,
            sessionKey: "chat",
            toolName: "Bash",
            detail: command,
            inputJSON: #"{"command":"\#(command)"}"#,
            suggestions: []
        )
    }

    @Test func parsesBangShellCommands() {
        #expect(BangCommand.command(from: "! echo hi") == "echo hi")
        #expect(BangCommand.command(from: "!gcloud auth login") == "gcloud auth login")
        #expect(BangCommand.command(from: "echo hi") == nil)
        #expect(BangCommand.needsTerminal("gcloud auth login"))
        #expect(!BangCommand.needsTerminal("echo hi"))
        let suggested = BangCommand.suggestedCommands(
            in: "Команду gcloud auth login потрібно виконати у вашій оболонці. Вона відкриває браузерний OAuth-вхід, який я в цій сесії не можу пройти."
        )
        #expect(suggested.contains("gcloud auth login"))
        #expect(BangCommand.suggestedCommands(in: "The tests passed.").isEmpty)
        let status = """
        Cron is healthy. Check the terminal output.
        `exceeding` `expiring` `expiring_store` `cron.error` `cron.duration`
        `gke_forma-prod-01_us-west2_cluster-1`
        `kubectl logs`
        `api-service-644948546b-8rlhk`
        `6b2f891a000000009e19daaa85c11ea7`
        """
        #expect(BangCommand.suggestedCommands(in: status).isEmpty)
        let asked = "Run this command in your shell: `gcloud auth login`. Also see `cron.error`."
        #expect(BangCommand.suggestedCommands(in: asked) == ["gcloud auth login"])
    }

    @Test func buildsTerminalFollowUpFromOutput() {
        #expect(TerminalTranscript.injectableCommand("gcloud auth login") == "gcloud auth login")
        #expect(TerminalTranscript.injectableCommand("echo hi\nrm -rf /") == nil)
        let prompt = TerminalTranscript.followUp(command: "gcloud auth login", output: "You are now logged in.")
        #expect(prompt.contains("gcloud auth login"))
        #expect(prompt.contains("You are now logged in."))
        let long = String(repeating: "a", count: TerminalTranscript.outputLimit + 40)
        #expect(TerminalTranscript.clipped(long).count == TerminalTranscript.outputLimit)
    }

    @Test func runsLocalShellCommandInWorkingDirectory() throws {
        let cwd = FileManager.default.temporaryDirectory.appendingPathComponent("xcombiner-shell-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: cwd, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: cwd) }
        let result = try ShellCommandRunner.run(command: "pwd", cwd: cwd)
        #expect(result.status == 0)
        #expect(!result.timedOut)
        #expect(result.output.contains(cwd.lastPathComponent))
    }

    @Test func storesNotesInSQLite() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("xcombiner-notes-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = NotesStore(root: root)
        store.save(sessionId: "chat-1", text: "Keep the refund path.")
        #expect(store.load(sessionId: "chat-1") == "Keep the refund path.")
        store.save(sessionId: "chat-1", text: "   ")
        #expect(store.load(sessionId: "chat-1").isEmpty)
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("notes.sqlite").path))
    }

    @Test func migratesLegacyNoteFilesIntoSQLite() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("xcombiner-notes-\(UUID().uuidString)", isDirectory: true)
        let legacy = root.appendingPathComponent("notes", isDirectory: true)
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try "Migrated note".write(to: legacy.appendingPathComponent("chat-2.txt"), atomically: true, encoding: .utf8)
        try "".write(to: legacy.appendingPathComponent("empty.txt"), atomically: true, encoding: .utf8)
        let store = NotesStore(root: root)
        #expect(store.load(sessionId: "chat-2") == "Migrated note")
        #expect(store.load(sessionId: "empty").isEmpty)
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("notes-legacy").path))
    }

    @Test func movesNotesWhenAChatGetsASessionId() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("xcombiner-notes-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = NotesStore(root: root)
        store.save(sessionId: "new-chat", text: "Draft note")
        store.move(from: "new-chat", to: "session-9")
        #expect(store.load(sessionId: "session-9") == "Draft note")
        #expect(store.load(sessionId: "new-chat").isEmpty)
    }

    @Test func buildsNotesSummaryPromptFromTranscript() {
        let messages = [
            ChatMessage(id: "1", role: "user", text: "Add a refund endpoint", cards: []),
            ChatMessage(
                id: "2",
                role: "assistant",
                text: "I added the route.",
                cards: [ChatCard(kind: .edit, title: "Edit", detail: "api/refunds.ts", filePath: "api/refunds.ts")]
            ),
        ]
        let prompt = NotesSummary.userPrompt(
            title: "Add refund endpoint",
            changedFiles: ["api/refunds.ts"],
            messages: messages,
            existingNotes: "Ask about currency",
            omittedEarlierMessages: true
        )
        #expect(NotesSummary.systemPrompt.contains("Goal"))
        #expect(NotesSummary.systemPrompt.contains("Do not use tools."))
        #expect(prompt.contains("Add a refund endpoint"))
        #expect(prompt.contains("Edited api/refunds.ts"))
        #expect(prompt.contains("Your notes"))
        #expect(prompt.contains("Earlier messages were omitted."))
        #expect(NotesSummary.warning.contains("never runs it automatically"))
    }

    @Test func opensChatInFocusedPaneUnlessAlreadyVisible() {
        let left = ChatPane(id: UUID(), chatId: "a")
        let right = ChatPane(id: UUID(), chatId: "b")
        #expect(ChatSplitLayout.opening(chatId: "b", panes: [left, right], focusedPaneId: left.id) == .focus(right.id))
        #expect(ChatSplitLayout.opening(chatId: "c", panes: [left, right], focusedPaneId: left.id) == .replace(paneId: left.id, chatId: "c"))
        #expect(ChatSplitLayout.canSplit([left]))
        #expect(!ChatSplitLayout.canSplit([left, right]))
    }

    @Test func closesSplitPaneAndKeepsRemainingFocus() {
        let left = ChatPane(id: UUID(), chatId: "a")
        let right = ChatPane(id: UUID(), chatId: "b")
        let closedFocused = ChatSplitLayout.closing(paneId: right.id, panes: [left, right], focusedPaneId: right.id)
        #expect(closedFocused?.panes == [left])
        #expect(closedFocused?.focusedPaneId == left.id)
        #expect(ChatSplitLayout.closing(paneId: left.id, panes: [left], focusedPaneId: left.id) == nil)
        #expect(ChatSplit.clampedRatio(0.1) == 0.25)
        #expect(ChatSplit.clampedRatio(0.9) == 0.75)
    }

    @Test func highlightsEveryVisibleSplitChat() {
        let session = SessionSummary(sessionId: "1", title: "Fix login", cwd: "/tmp/api", gitBranch: "main", lastModified: Date(), status: .idle, isExternal: false, waitingFor: nil)
        let other = SessionSummary(sessionId: "2", title: "Add tests", cwd: "/tmp/api", gitBranch: "main", lastModified: Date(), status: .idle, isExternal: false, waitingFor: nil)
        let rows = SidebarListBuilder.rows(
            needsYou: [],
            groups: [ChatGroup(name: "api", sessions: [session, other])],
            collapsed: [],
            searchQuery: "",
            selectedSessionId: "1",
            visibleSessionIds: ["1", "2"]
        )
        #expect(rows.contains(.session(session, selected: true, waiting: false)))
        #expect(rows.contains(.session(other, selected: true, waiting: false)))
    }

    @Test func skipsNotificationsForVisibleSplitChats() {
        #expect(ActionNotificationPolicy.shouldNotify(enabled: true, appActive: true, selectedSessionId: "a", sessionId: "b", visibleSessionIds: ["a", "b"]) == false)
        #expect(ActionNotificationPolicy.shouldNotify(enabled: true, appActive: true, selectedSessionId: "a", sessionId: "c", visibleSessionIds: ["a", "b"]))
    }

    @Test func buildsTerminalResumeCommand() {
        let sessionId = "58b212e7-dc40-443c-a121-678a6cbbc8a9"
        #expect(TerminalHandoff.sessionId(chatId: "new-1", sessionId: sessionId) == sessionId)
        #expect(TerminalHandoff.sessionId(chatId: "new-1", sessionId: nil) == nil)
        #expect(
            TerminalHandoff.command(
                cliPath: "/usr/local/bin/claude",
                cwd: "/tmp/api service",
                sessionId: sessionId
            ) == "cd '/tmp/api service' && '/usr/local/bin/claude' --resume '\(sessionId)'"
        )
        #expect(TerminalHandoff.command(cliPath: "/bin/claude", cwd: "/tmp", sessionId: "not-a-session") == nil)
        #expect(TerminalHandoff.shellQuote("O'Brien") == "'O'\\''Brien'")
    }

    @Test func insertsDroppedFileMentionsIntoDraft() {
        let project = "/tmp/api"
        #expect(DroppedFiles.mention(for: URL(fileURLWithPath: "/tmp/api/Sources/App.swift"), projectPath: project) == "@Sources/App.swift")
        #expect(DroppedFiles.mention(for: URL(fileURLWithPath: "/tmp/other/Read me.md"), projectPath: project) == "@\"/tmp/other/Read me.md\"")
        #expect(DroppedFiles.insert(["@Sources/App.swift"], into: "") == "@Sources/App.swift")
        #expect(DroppedFiles.insert(["@notes.md"], into: "Look at") == "Look at @notes.md")
        #expect(DroppedFiles.insert(["@a.swift", "@b.swift"], into: "See ") == "See @a.swift @b.swift")
    }
}
