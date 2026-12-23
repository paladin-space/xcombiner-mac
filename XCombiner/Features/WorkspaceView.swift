import SwiftUI

struct WorkspaceView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model)
        } detail: {
            ChatView(model: model)
        }
        .sheet(isPresented: $model.showSettings) {
            SettingsView(model: model)
        }
    }
}

struct SidebarView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Circle()
                    .fill(Color(red: 0.25, green: 0.44, blue: 0.40))
                    .frame(width: 36, height: 36)
                    .overlay(Text(initials).font(.caption.weight(.semibold)).foregroundStyle(.white))
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.userName).font(.headline).foregroundStyle(Theme.text)
                    Text("Claude Code is connected").font(.caption).foregroundStyle(Theme.muted)
                }
                Spacer()
                Button {
                    model.startNewChat()
                } label: {
                    Image(systemName: "plus")
                }
                .help("New chat")
            }
            .padding(16)

            List(selection: $model.selectedSessionId) {
                if !needsYou.isEmpty {
                    Section("Needs you · \(needsYou.count)") {
                        ForEach(needsYou) { session in
                            sessionRow(session)
                        }
                    }
                }
                Section(model.selectedFolder?.lastPathComponent ?? "Chats") {
                    ForEach(model.sessions) { session in
                        sessionRow(session)
                    }
                }
            }
            .listStyle(.sidebar)
            .onChange(of: model.selectedSessionId) { _, newValue in
                guard let newValue, let session = model.sessions.first(where: { $0.sessionId == newValue }) else { return }
                Task { await model.openSession(session) }
            }

            HStack {
                Button {
                    model.showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                Spacer()
                Button("Add folder") { model.chooseFolder() }
            }
            .padding(12)
        }
        .background(Theme.sidebar)
        .navigationSplitViewColumnWidth(min: 240, ideal: 288)
    }

    private var needsYou: [SessionSummary] {
        model.sessions.filter { $0.status == .waiting }
    }

    private var initials: String {
        let parts = model.userName.split(separator: " ")
        let letters = parts.prefix(2).compactMap { $0.first }
        return letters.isEmpty ? "U" : String(letters)
    }

    private func sessionRow(_ session: SessionSummary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(session.title).lineLimit(1)
            HStack {
                Text(session.waitingFor ?? session.gitBranch ?? session.status.rawValue)
                    .foregroundStyle(session.status == .waiting ? Theme.wait : Theme.muted)
                if session.isExternal {
                    Text("Terminal")
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .background(Theme.card)
                        .clipShape(Capsule())
                }
            }
            .font(.caption)
        }
        .tag(session.sessionId)
    }
}

struct ChatView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if let session = currentSession, session.isExternal {
                TerminalBanner(session: session)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(model.messages) { message in
                            MessageRow(message: message)
                        }
                        if !model.liveText.isEmpty {
                            MessageRow(message: ChatMessage(id: "live", role: "assistant", text: model.liveText, cards: []))
                        }
                    }
                    .padding(24)
                }
                composer
            }
        }
        .background(Theme.window)
    }

    private var currentSession: SessionSummary? {
        model.sessions.first { $0.sessionId == model.selectedSessionId }
    }

    private var composer: some View {
        VStack(spacing: 12) {
            if let plan = model.pendingPlan {
                PlanCard(plan: plan) { decision in
                    Task { await model.answerPermission(decision) }
                }
            } else if !model.pendingQuestions.isEmpty, let permission = model.pendingPermission {
                QuestionCard(questions: model.pendingQuestions) { answers in
                    Task { await model.answerPermission(.answerQuestions(answers)) }
                } onSkip: {
                    Task { await model.answerPermission(.deny) }
                }
                .id(permission.id)
            } else if let permission = model.pendingPermission {
                PermissionCard(request: permission) { decision in
                    Task { await model.answerPermission(decision) }
                }
            }
            HStack {
                TextField("Message Claude", text: $model.draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .onSubmit { Task { await model.sendDraft() } }
                Button("Send") { Task { await model.sendDraft() } }
                    .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(12)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .padding(16)
        .background(Theme.panel)
    }
}

struct MessageRow: View {
    let message: ChatMessage

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(message.role == "user" ? "You" : "Claude")
                .font(.caption.weight(.semibold))
                .foregroundStyle(message.role == "user" ? Theme.muted : Theme.accent)
            if !message.text.isEmpty {
                Text(message.text).foregroundStyle(Theme.text)
            }
            ForEach(message.cards) { card in
                HStack {
                    Text(card.title).font(.system(.caption, design: .monospaced).weight(.semibold))
                    Text(card.detail).font(.system(.caption, design: .monospaced)).lineLimit(1)
                }
                .padding(8)
                .background(Theme.card)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .frame(maxWidth: .infinity, alignment: message.role == "user" ? .trailing : .leading)
    }
}

struct TerminalBanner: View {
    let session: SessionSummary

    var body: some View {
        VStack(spacing: 12) {
            Text("This session is open in Terminal")
                .font(.title2.weight(.semibold))
            Text("This session is open in Terminal. Close it there to continue here.")
                .foregroundStyle(Theme.muted)
            Text("Terminal")
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Theme.card)
                .clipShape(Capsule())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
