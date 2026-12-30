import Foundation

struct PastedSegment: Equatable, Sendable {
    let id: String
    let text: String
}

enum PastedContent {
    private static let regex = try! NSRegularExpression(
        pattern: #"<pasted_content\b[^>]*>([\s\S]*?)</pasted_content>"#,
        options: .caseInsensitive
    )
    private static let leftover = try! NSRegularExpression(
        pattern: #"</?pasted_content\b[^>]*>"#,
        options: .caseInsensitive
    )

    static func split(_ text: String) -> (visible: String, pastes: [PastedSegment]) {
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var pastes: [PastedSegment] = []
        for (index, match) in matches.enumerated() {
            let body = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty {
                pastes.append(PastedSegment(id: "paste-\(index)", text: body))
            }
        }
        var visible = regex.stringByReplacingMatches(
            in: text,
            range: NSRange(location: 0, length: ns.length),
            withTemplate: ""
        )
        visible = leftover.stringByReplacingMatches(
            in: visible,
            range: NSRange(location: 0, length: (visible as NSString).length),
            withTemplate: ""
        )
        return (visible.trimmingCharacters(in: .whitespacesAndNewlines), pastes)
    }
}
