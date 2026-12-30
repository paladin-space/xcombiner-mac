import SwiftUI

struct PermissionCard: View {
    let request: PermissionRequest
    let onDecision: (PermissionDecision) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(request.toolName) wants permission")
                .font(.headline)
                .foregroundStyle(Theme.wait)
            Text(request.detail)
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(Theme.text)
            if let suggestion = request.suggestions.first {
                Text("Always allow will save \(suggestion.ruleText) for every chat.")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
            }
            HStack {
                Button("Deny") { onDecision(.deny) }
                Button("Always allow") { onDecision(.alwaysAllow) }
                Spacer()
                Button("Allow once") { onDecision(.allowOnce) }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .background(Theme.waitBackground)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.wait.opacity(0.45)))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct ShellCommandCard: View {
    let commands: [String]
    let onRun: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Run this in your shell")
                .font(.headline)
                .foregroundStyle(Theme.wait)
            Text("Claude asked you to run this outside the chat. Interactive logins open the Terminal tab.")
                .font(.caption)
                .foregroundStyle(Theme.muted)
            ForEach(commands, id: \.self) { command in
                HStack {
                    Text(command)
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(Theme.text)
                        .textSelection(.enabled)
                    Spacer()
                    Button("Run") { onRun(command) }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(14)
        .background(Theme.waitBackground)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.wait.opacity(0.45)))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct QuestionCard: View {
    let questions: [UserQuestion]
    let onSubmit: ([String: String]) -> Void
    let onSkip: () -> Void
    @State private var selected: [String: Set<String>] = [:]
    @State private var other: [String: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(questions) { question in
                Text(question.question).font(.headline).foregroundStyle(Theme.wait)
                ForEach(question.options, id: \.label) { option in
                    Toggle(isOn: binding(for: question, label: option.label)) {
                        VStack(alignment: .leading) {
                            Text(option.label)
                            Text(option.description).font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                    .toggleStyle(.button)
                }
                TextField("Other", text: otherBinding(for: question.question))
                    .textFieldStyle(.roundedBorder)
            }
            HStack {
                Button("Skip", action: onSkip)
                Spacer()
                Button("Send answers") {
                    onSubmit(encodedAnswers())
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .background(Theme.waitBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func binding(for question: UserQuestion, label: String) -> Binding<Bool> {
        Binding(
            get: { selected[question.question, default: []].contains(label) },
            set: { isOn in
                var set = selected[question.question, default: []]
                if question.multiSelect {
                    if isOn { set.insert(label) } else { set.remove(label) }
                } else {
                    set = isOn ? [label] : []
                }
                selected[question.question] = set
            }
        )
    }

    private func otherBinding(for question: String) -> Binding<String> {
        Binding(
            get: { other[question, default: ""] },
            set: { other[question] = $0 }
        )
    }

    private func encodedAnswers() -> [String: String] {
        var answers: [String: String] = [:]
        for question in questions {
            let labels = Array(selected[question.question, default: []])
            answers[question.question] = QuestionAnswerFormatter.encode(selected: labels, other: other[question.question])
        }
        return answers
    }
}

struct PlanCard: View {
    let plan: PlanApproval
    let onDecision: (PermissionDecision) -> Void
    @State private var suggestion = ""
    @State private var showFull = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Plan is ready").font(.headline).foregroundStyle(Theme.wait)
            Text(showFull ? plan.plan : String(plan.plan.prefix(280)))
                .foregroundStyle(Theme.text)
            if plan.plan.count > 280 {
                Button(showFull ? "Hide full plan" : "Show full plan") { showFull.toggle() }
            }
            TextField("Suggest changes", text: $suggestion)
                .textFieldStyle(.roundedBorder)
            HStack {
                Button("Keep planning") { onDecision(.keepPlanning("")) }
                Button("Suggest changes") { onDecision(.keepPlanning(suggestion)) }
                    .disabled(suggestion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Spacer()
                Button("Approve plan") { onDecision(.approvePlan) }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .background(Theme.waitBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
