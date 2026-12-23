import Foundation

enum QuestionAnswerFormatter {
    static func encode(selected: [String], other: String?) -> String {
        var values = selected
        if let other, !other.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            values.append(other.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return values.joined(separator: ", ")
    }
}
