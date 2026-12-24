import Foundation

enum ModelSwitchPolicy {
    static func needsWarning(chatHasTurns: Bool, currentModel: String, nextModel: String) -> Bool {
        chatHasTurns && currentModel != nextModel
    }
}
