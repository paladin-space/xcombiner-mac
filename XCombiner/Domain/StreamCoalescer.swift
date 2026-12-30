import Foundation

enum StreamCoalescer {
    static let flushIntervalNanoseconds: UInt64 = 80_000_000

    static func append(_ chunk: String, onto pending: String) -> String {
        pending + chunk
    }

    static func flush(liveText: String, pending: String) -> (liveText: String, pending: String) {
        (liveText + pending, "")
    }
}
