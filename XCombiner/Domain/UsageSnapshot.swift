import Foundation

struct UsageSnapshot: Equatable, Sendable {
    var plan: PlanUsage?
    var stats: LocalUsageStats?
    var planError: String?
    var statsError: String?

    var hasContent: Bool {
        plan != nil || stats != nil
    }

    static func parse(_ payload: [String: Any]) -> UsageSnapshot {
        UsageSnapshot(
            plan: PlanUsage.parse(payload["plan"] as? [String: Any]),
            stats: LocalUsageStats.parse(payload["stats"] as? [String: Any]),
            planError: stringValue(payload["planError"]),
            statsError: stringValue(payload["statsError"])
        )
    }
}

struct PlanUsage: Equatable, Sendable {
    var available: Bool
    var subscriptionType: String?
    var windows: [PlanUsageWindow]
    var extraUsage: ExtraUsage?

    static func parse(_ payload: [String: Any]?) -> PlanUsage? {
        guard let payload else { return nil }
        return PlanUsage(
            available: payload["available"] as? Bool ?? false,
            subscriptionType: stringValue(payload["subscriptionType"]),
            windows: (payload["windows"] as? [[String: Any]] ?? []).compactMap(PlanUsageWindow.parse),
            extraUsage: ExtraUsage.parse(payload["extraUsage"] as? [String: Any])
        )
    }
}

struct PlanUsageWindow: Equatable, Identifiable, Sendable {
    var id: String
    var label: String
    var utilization: Double
    var resetsAt: Date?

    static func parse(_ payload: [String: Any]) -> PlanUsageWindow? {
        guard let id = stringValue(payload["id"]), let label = stringValue(payload["label"]) else { return nil }
        guard let utilization = doubleValue(payload["utilization"]) else { return nil }
        return PlanUsageWindow(
            id: id,
            label: label,
            utilization: utilization,
            resetsAt: parseISODate(payload["resetsAt"])
        )
    }
}

struct ExtraUsage: Equatable, Sendable {
    var monthlyLimit: Double?
    var usedCredits: Double?
    var utilization: Double?
    var currency: String?

    static func parse(_ payload: [String: Any]?) -> ExtraUsage? {
        guard let payload else { return nil }
        return ExtraUsage(
            monthlyLimit: doubleValue(payload["monthlyLimit"]),
            usedCredits: doubleValue(payload["usedCredits"]),
            utilization: doubleValue(payload["utilization"]),
            currency: stringValue(payload["currency"])
        )
    }
}

struct LocalUsageStats: Equatable, Sendable {
    var totalSessions: Int
    var totalMessages: Int
    var activeDays: Int
    var days: [DailyUsageDay]

    static func parse(_ payload: [String: Any]?) -> LocalUsageStats? {
        guard let payload else { return nil }
        return LocalUsageStats(
            totalSessions: intValue(payload["totalSessions"]) ?? 0,
            totalMessages: intValue(payload["totalMessages"]) ?? 0,
            activeDays: intValue(payload["activeDays"]) ?? 0,
            days: (payload["days"] as? [[String: Any]] ?? []).compactMap(DailyUsageDay.parse)
        )
    }
}

struct DailyUsageDay: Equatable, Sendable {
    var date: String
    var models: [DailyModelUsage]

    var totalTokens: Int {
        models.reduce(0) { $0 + $1.tokens }
    }

    static func parse(_ payload: [String: Any]) -> DailyUsageDay? {
        guard let date = stringValue(payload["date"]), !date.isEmpty else { return nil }
        return DailyUsageDay(
            date: date,
            models: (payload["models"] as? [[String: Any]] ?? []).compactMap(DailyModelUsage.parse)
        )
    }
}

struct DailyModelUsage: Equatable, Sendable {
    var name: String
    var tokens: Int

    static func parse(_ payload: [String: Any]) -> DailyModelUsage? {
        guard let name = stringValue(payload["name"]), !name.isEmpty else { return nil }
        return DailyModelUsage(name: name, tokens: intValue(payload["tokens"]) ?? 0)
    }
}

struct UsageChartPoint: Equatable, Identifiable, Sendable {
    var id: String { "\(day)-\(model)" }
    var day: String
    var date: Date
    var model: String
    var tokens: Int
}

enum UsageChart {
    static let dayCount = 30

    static func points(from days: [DailyUsageDay], endingOn end: Date = Date(), calendar: Calendar = .current) -> [UsageChartPoint] {
        let byDate = Dictionary(uniqueKeysWithValues: days.map { ($0.date, $0) })
        let endDay = calendar.startOfDay(for: end)
        return (0..<dayCount).reversed().flatMap { offset -> [UsageChartPoint] in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: endDay) else { return [] }
            let key = dayKey(date, calendar: calendar)
            let models = byDate[key]?.models.filter { $0.tokens > 0 } ?? []
            if models.isEmpty {
                return [UsageChartPoint(day: key, date: date, model: "None", tokens: 0)]
            }
            return models.map { UsageChartPoint(day: key, date: date, model: $0.name, tokens: $0.tokens) }
        }
    }

    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

enum UsageFormat {
    static func tokens(_ value: Int) -> String {
        let number = Double(value)
        if value >= 1_000_000 {
            return String(format: "%.1fM", number / 1_000_000)
        }
        if value >= 1_000 {
            return String(format: "%.0fK", number / 1_000)
        }
        return "\(value)"
    }

    static func percent(_ value: Double) -> String {
        if value == value.rounded() {
            return "\(Int(value.rounded()))%"
        }
        return String(format: "%.1f%%", value)
    }

    static func reset(_ date: Date?) -> String? {
        guard let date else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d 'at' h:mm a"
        return "Resets \(formatter.string(from: date))"
    }

    static func modelName(_ raw: String) -> String {
        let trimmed = raw.hasPrefix("claude-") ? String(raw.dropFirst("claude-".count)) : raw
        return trimmed.replacingOccurrences(of: "-", with: " ").capitalized
    }

    static func count(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

private func stringValue(_ value: Any?) -> String? {
    guard let text = value as? String else { return nil }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

private func intValue(_ value: Any?) -> Int? {
    if let int = value as? Int { return int }
    return (value as? NSNumber)?.intValue
}

private func doubleValue(_ value: Any?) -> Double? {
    if let double = value as? Double { return double }
    if let int = value as? Int { return Double(int) }
    return (value as? NSNumber)?.doubleValue
}

private func parseISODate(_ value: Any?) -> Date? {
    guard let text = stringValue(value) else { return nil }
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return fractional.date(from: text) ?? ISO8601DateFormatter().date(from: text)
}
