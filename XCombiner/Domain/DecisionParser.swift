import Foundation

enum DecisionParser {
    static func questions(from request: PermissionRequest) -> [UserQuestion] {
        guard request.toolName == "AskUserQuestion",
              let data = request.inputJSON.data(using: .utf8),
              let input = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let questions = input["questions"] as? [[String: Any]] else { return [] }
        return questions.map { question in
            let options = (question["options"] as? [[String: Any]] ?? []).map {
                UserQuestionOption(label: $0["label"] as? String ?? "", description: $0["description"] as? String ?? "")
            }
            return UserQuestion(
                question: question["question"] as? String ?? "",
                header: question["header"] as? String ?? "",
                options: options,
                multiSelect: question["multiSelect"] as? Bool ?? false
            )
        }
    }

    static func plan(from request: PermissionRequest) -> PlanApproval? {
        guard request.toolName == "ExitPlanMode",
              let data = request.inputJSON.data(using: .utf8),
              let input = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return PlanApproval(plan: input["plan"] as? String ?? "Plan is ready.")
    }
}
