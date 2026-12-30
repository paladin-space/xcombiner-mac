import Charts
import SwiftUI

struct UsageSettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let error = model.usageLoadError {
                    errorCard(error)
                }
                if model.usageSnapshot != nil {
                    planSection
                    chartSection
                    totalsSection
                    notesSection
                } else if model.usageLoadError == nil {
                    loadingCard
                }
            }
            .padding(24)
        }
        .task { await model.loadUsage() }
    }

    private var header: some View {
        HStack {
            Text("Claude usage")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.text)
            Spacer()
            Button(model.isLoadingUsage ? "Refreshing…" : "Refresh") {
                Task { await model.loadUsage(force: true) }
            }
            .buttonStyle(.plain)
            .foregroundStyle(model.isLoadingUsage ? Theme.muted : Theme.accent)
            .disabled(model.isLoadingUsage)
        }
    }

    private func errorCard(_ message: String) -> some View {
        usageCard("Usage") {
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(Theme.wait)
        }
    }

    private var loadingCard: some View {
        usageCard("Loading") {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("Reading plan limits and local Claude Code history…")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private var planSection: some View {
        usageCard("Plan limits") {
            if let error = model.usageSnapshot?.planError {
                Text(error)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.wait)
            } else if let plan = model.usageSnapshot?.plan, plan.available, !plan.windows.isEmpty {
                if let subscription = plan.subscriptionType {
                    Text(subscription.capitalized)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.muted)
                }
                ForEach(plan.windows) { window in
                    planMeter(window)
                }
                if let extra = plan.extraUsage {
                    extraUsageRow(extra)
                }
            } else {
                Text("Plan limits are available for Claude.ai subscriptions.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private var chartSection: some View {
        usageCard("Last 30 days") {
            if let error = model.usageSnapshot?.statsError {
                Text(error)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.wait)
            } else if let stats = model.usageSnapshot?.stats {
                UsageChartView(days: stats.days)
            } else {
                Text("Local usage history is not available yet.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private var totalsSection: some View {
        usageCard("On this Mac") {
            if let stats = model.usageSnapshot?.stats {
                labeledValue("Sessions", UsageFormat.count(stats.totalSessions))
                labeledValue("Messages", UsageFormat.count(stats.totalMessages))
                labeledValue("Active days", UsageFormat.count(stats.activeDays))
            } else {
                Text("Totals appear after local history loads.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private var notesSection: some View {
        usageCard("About these numbers") {
            note("Plan limits come from your Claude account.")
            note("The chart counts Claude Code sessions on this Mac only.")
            note("XCombiner never sends model requests to load this tab.")
        }
    }

    private func planMeter(_ window: PlanUsageWindow) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(window.label)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.text)
                Spacer()
                Text(UsageFormat.percent(window.utilization))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.stroke)
                    Capsule()
                        .fill(meterColor(window.utilization))
                        .frame(width: proxy.size.width * min(max(window.utilization, 0), 100) / 100)
                }
            }
            .frame(height: 8)
            if let reset = UsageFormat.reset(window.resetsAt) {
                Text(reset)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private func extraUsageRow(_ extra: ExtraUsage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Extra usage")
                .font(.system(size: 13))
                .foregroundStyle(Theme.text)
            if let utilization = extra.utilization {
                Text(UsageFormat.percent(utilization))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private func labeledValue(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
            Spacer()
            Text(value)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Theme.chatText)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(Theme.chatText)
    }

    private func meterColor(_ utilization: Double) -> Color {
        utilization >= 80 ? Theme.wait : Theme.accent
    }

    private func usageCard(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.text)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.stroke))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

private struct UsageChartView: View {
    let days: [DailyUsageDay]

    private var points: [UsageChartPoint] {
        UsageChart.points(from: days)
    }

    private var models: [String] {
        Array(Set(points.map(\.model).filter { $0 != "None" })).sorted()
    }

    var body: some View {
        if days.allSatisfy({ $0.totalTokens == 0 }) {
            Text("No local Claude Code usage in the last 30 days.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
        } else {
            Chart(points.filter { $0.model != "None" }) { point in
                BarMark(
                    x: .value("Day", point.date, unit: .day),
                    y: .value("Tokens", point.tokens)
                )
                .foregroundStyle(by: .value("Model", UsageFormat.modelName(point.model)))
            }
            .chartXScale(domain: chartDomain)
            .chartForegroundStyleScale(
                domain: models.map(UsageFormat.modelName),
                range: chartColors
            )
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 5)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Theme.stroke)
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                        .foregroundStyle(Theme.muted)
                }
            }
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Theme.stroke)
                    AxisValueLabel {
                        if let tokens = value.as(Int.self) {
                            Text(UsageFormat.tokens(tokens))
                                .foregroundStyle(Theme.muted)
                        }
                    }
                }
            }
            .chartLegend(position: .bottom, alignment: .leading)
            .frame(height: 220)
        }
    }

    private var chartDomain: ClosedRange<Date> {
        let dates = points.map(\.date)
        let start = dates.first ?? Date()
        let end = dates.last ?? start
        return start...end
    }

    private var chartColors: [Color] {
        let palette = [Theme.accent, Theme.claude, Theme.ok, Theme.wait, Color.purple, Color.pink]
        if models.isEmpty { return [Theme.stroke] }
        return models.indices.map { palette[$0 % palette.count] }
    }
}
