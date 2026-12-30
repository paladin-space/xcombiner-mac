import Foundation

@MainActor
enum PaneScroll {
    static var chat = false
    static var sidebar = false

    static var any: Bool { chat || sidebar }
}
