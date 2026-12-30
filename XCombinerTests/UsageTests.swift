import Foundation
import Testing
@testable import XCombiner

struct UsageTests {
    @Test func parsesUsageSnapshotFromHelperPayload() {
        let snapshot = UsageSnapshot.parse([
            "plan": [
                "available": true,
                "subscriptionType": "team",
                "windows": [[
                    "id": "five_hour",
                    "label": "5-hour window",
                    "utilization": 12.5,
                    "resetsAt": "2026-12-26T18:10:00.000Z",
                ]],
            ],
            "stats": [
                "totalSessions": 12,
                "totalMessages": 340,
                "activeDays": 4,
                "days": [[
                    "date": "2026-12-26",
                    "models": [["name": "claude-haiku-5-5", "tokens": 1500]],
                ]],
            ],
        ])
        #expect(snapshot.plan?.windows.first?.utilization == 12.5)
        #expect(snapshot.plan?.windows.first?.resetsAt != nil)
        #expect(snapshot.stats?.days.first?.totalTokens == 1500)
        #expect(snapshot.hasContent)
    }

    @Test func fillsMissingChartDays() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let end = ISO8601DateFormatter().date(from: "2026-12-26T12:00:00Z")!
        let points = UsageChart.points(
            from: [DailyUsageDay(date: "2026-12-26", models: [DailyModelUsage(name: "claude-opus-5-5", tokens: 20)])],
            endingOn: end,
            calendar: calendar
        )
        #expect(points.count == 30)
        #expect(points.last?.tokens == 20)
        #expect(points.first?.tokens == 0)
        #expect(points.first?.day == "2026-11-27")
    }

    @Test func formatsUsageValues() {
        #expect(UsageFormat.tokens(950) == "950")
        #expect(UsageFormat.tokens(12_400) == "12K")
        #expect(UsageFormat.tokens(2_500_000) == "2.5M")
        #expect(UsageFormat.percent(9) == "9%")
        #expect(UsageFormat.modelName("claude-haiku-5-5") == "Haiku 5 5")
    }
}
