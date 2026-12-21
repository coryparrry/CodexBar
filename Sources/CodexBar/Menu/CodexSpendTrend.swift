import Charts
import CodexBarCore
import SwiftUI

struct CodexSpendTrend: View {
    typealias Point = InlineUsageDashboardModel.Point
    let dashboard: InlineUsageDashboardModel
    let costsSpanAccounts: Bool
    @State private var selection: String?
    @State private var expanded = false

    static func visibleDays(_ points: [Point]) -> [Point] {
        let recent = points.suffix(7)
        return recent.contains { ($0.value ?? 0) > 0 } ? Array(recent) : points
    }

    /// Keep recent gaps on the right so an old measurement cannot look like today's spending.
    static func plotDays(_ days: [Point]) -> [Point] {
        let recorded = days.drop { $0.value == nil }
        return Array(recorded)
    }

    static func runIDs(_ days: [Point]) -> [Int] {
        var run = 0
        return days.map { day in
            if day.value == nil { run += 1 }
            return run
        }
    }

    var body: some View {
        let recent = self.dashboard.currencyCode == nil ? self.dashboard.points : Self
            .visibleDays(self.dashboard.points)
        let days = self.expanded ? self.dashboard.points : recent
        let plotted = Self.plotDays(days)
        let selected = plotted.first { $0.id == self.selection }
        let title = days.count < self.dashboard.points.count
            ? L("Daily spend · %@", L("7d"))
            : self.dashboard.chartTitle ?? self.dashboard.accessibilityLabel
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if let summary = selected?.hoverSummary {
                    Text(summary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                } else {
                    if recent.count < self.dashboard.points.count {
                        Button {
                            self.expanded.toggle()
                            self.selection = nil
                        } label: {
                            Label(title, systemImage: "arrow.left.arrow.right")
                                .fontWeight(.semibold)
                        }
                        .buttonStyle(.plain)
                        .help(self.expanded ? L("7d") : self.dashboard.chartTitle ?? self.dashboard.accessibilityLabel)
                    } else {
                        Text(title).fontWeight(.semibold)
                    }
                    Spacer(minLength: 4)
                    if self.costsSpanAccounts {
                        Label(L("This Mac"), systemImage: "desktopcomputer")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(minHeight: 17)
            if let peak = plotted.compactMap(\.value).max() {
                HStack(alignment: .center, spacing: 10) {
                    if let today = self.dashboard.codexCostRows.first {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(today.period).font(.subheadline).foregroundStyle(.secondary)
                            Text(today.cost).font(.usageTotal).lineLimit(1).minimumScaleFactor(0.7)
                            Text(L("%@ tokens", today.tokens)).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(width: 103, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                    self.plot(plotted)
                        .chartYScale(domain: 0...(peak > 0 ? peak : 1))
                    if self.dashboard.codexCostRows.isEmpty, peak > 0, let currency = self.dashboard.currencyCode {
                        Text(UsageFormatter.compactCurrencyString(peak, currencyCode: currency))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func plot(_ days: [Point]) -> some View {
        let groups = Self.runIDs(days)
        let accent = LinearGradient(colors: [.indigo, .blue, .teal], startPoint: .leading, endPoint: .trailing)
        let fill = LinearGradient(
            colors: [.cyan.opacity(0.32), .blue.opacity(0.02)],
            startPoint: .top,
            endPoint: .bottom)
        return Chart {
            ForEach(days.indices, id: \.self) { index in
                let day = days[index]
                if let value = day.value {
                    // A missing day breaks the line. Never interpolate across unknown spending.
                    let group = groups[index]
                    AreaMark(x: .value("Day", index), y: .value("Cost", value), series: .value("Run", group))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(fill)
                        .accessibilityHidden(true)
                    LineMark(x: .value("Day", index), y: .value("Cost", value), series: .value("Run", group))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2.3, lineCap: .round))
                        .foregroundStyle(accent)
                        .accessibilityHidden(true)
                    PointMark(x: .value("Day", index), y: .value("Cost", value))
                        .symbolSize(self.selection == day.id ? 70 : 22)
                        .foregroundStyle(accent)
                        .accessibilityLabel(day.accessibilityValue)
                }
            }
        }
        .chartXScale(
            domain: days.count == 1 ? -0.5...0.5 : 0...Double(days.count - 1),
            range: .plotDimension(padding: 4))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartOverlay { proxy in
            Color.clear.contentShape(Rectangle())
                .onContinuousHover { phase in
                    guard case let .active(location) = phase,
                          let x: Double = proxy.value(atX: location.x),
                          x.isFinite, x >= -0.5, x < Double(days.count) - 0.5
                    else {
                        self.selection = nil
                        return
                    }
                    self.selection = days[max(0, Int(x.rounded()))].id
                }
        }
        .frame(height: 46)
    }
}
