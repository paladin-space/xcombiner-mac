import SwiftUI

struct RulesEditorView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Grouping rules").font(.title2.weight(.semibold))
                    Text("Rules run from top to bottom, and the first match decides the group.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") {
                    model.persistGrouping()
                    model.showRulesEditor = false
                }
                .buttonStyle(.borderedProminent)
            }

            ScrollView {
                VStack(spacing: 0) {
                    ForEach($model.groupingRules) { $rule in
                        ruleRow($rule)
                    }
                    Button("Add rule") { model.addGroupingRule() }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(Theme.card)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Chats that match no rule").font(.headline)
                Picker("Unmatched chats", selection: $model.unmatchedPlacement) {
                    Text("Group them by project").tag(UnmatchedPlacement.project)
                    Text("Put them in one group called Other").tag(UnmatchedPlacement.other)
                }
                .pickerStyle(.radioGroup)
                .onChange(of: model.unmatchedPlacement) { _, _ in
                    model.persistGrouping()
                }
            }

            Text("Chats that need you always stay at the top. After you answer, they go back to their group.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(minWidth: 760, minHeight: 480)
        .onDisappear { model.persistGrouping() }
    }

    private func ruleRow(_ rule: Binding<GroupingRule>) -> some View {
        HStack(spacing: 8) {
            VStack(spacing: 2) {
                Button { model.moveGroupingRule(id: rule.wrappedValue.id, direction: -1) } label: {
                    Image(systemName: "chevron.up")
                }
                Button { model.moveGroupingRule(id: rule.wrappedValue.id, direction: 1) } label: {
                    Image(systemName: "chevron.down")
                }
            }
            .buttonStyle(.plain)
            Text("If")
            Picker("Field", selection: rule.field) {
                Text("Folder").tag(RuleField.folder)
                Text("Branch").tag(RuleField.branch)
                Text("Title").tag(RuleField.title)
            }
            .frame(width: 100)
            Picker("Compare", selection: rule.op) {
                Text("is").tag(RuleOperator.equals)
                Text("starts with").tag(RuleOperator.startsWith)
                Text("contains").tag(RuleOperator.contains)
            }
            .frame(width: 120)
            TextField("Text to look for", text: rule.value)
            Text("put in")
            TextField("Group name", text: rule.group)
            Text("\(model.matchingRuleCount(rule.wrappedValue))")
                .foregroundStyle(Theme.muted)
                .frame(width: 28)
            Button {
                model.deleteGroupingRule(id: rule.wrappedValue.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .onChange(of: rule.wrappedValue) { _, _ in
            model.persistGrouping()
        }
    }
}
