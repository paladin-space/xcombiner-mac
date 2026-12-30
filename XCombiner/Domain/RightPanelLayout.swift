import Foundation

enum RightPanelLayout {
    static let minWidth: CGFloat = 370
    static let maxWidth: CGFloat = 640
    static let minChatWidth: CGFloat = 320

    static func clamped(
        _ width: CGFloat,
        available: CGFloat,
        leftWidth: CGFloat,
        chatMinWidth: CGFloat = minChatWidth
    ) -> CGFloat {
        let limit = min(maxWidth, max(minWidth, available - leftWidth - chatMinWidth))
        return min(limit, max(minWidth, width))
    }
}
