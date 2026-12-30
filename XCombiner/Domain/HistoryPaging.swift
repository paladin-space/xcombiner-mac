import Foundation

enum HistoryPaging {
    static let pageSize = 40
    static let initialWindowPages = 3
    static let initialWindowSize = pageSize * initialWindowPages
    static let scanCap = 2000

    static func nextOffset(loadedCount: Int) -> Int {
        loadedCount
    }

    static func hasMore(lastPageCount: Int) -> Bool {
        lastPageCount == pageSize
    }

    static func earlierOffset(currentStart: Int) -> Int {
        max(0, currentStart - pageSize)
    }

    static func windowStart(scannedCount: Int) -> Int {
        max(0, scannedCount - pageSize * initialWindowPages)
    }

    static func reachedScanCap(scannedCount: Int) -> Bool {
        scannedCount >= scanCap
    }
}
