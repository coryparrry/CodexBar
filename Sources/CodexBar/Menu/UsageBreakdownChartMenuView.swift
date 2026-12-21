import Charts
import CodexBarCore
import SwiftUI

@MainActor
struct UsageBreakdownChartMenuView: View {
    enum PresentationState: Equatable {
        case empty
        case totalsOnly
        case chart
    }

    private struct Point: Identifiable {
        let id: String
        let date: Date
        let service: String
        let creditsUsed: Double

        init(date: Date, service: String, creditsUsed: Double) {
            self.date = date
            self.service = service
            self.creditsUsed = creditsUsed
            self.id = "\(service)-\(Int(date.timeIntervalSince1970))- \(creditsUsed)"
        }
    }

    private let breakdown: [OpenAIDashboardDailyBreakdown]
    private let now: Date
    private let calendar: Calendar
    private let width: CGFloat
    @State private var selectedDayKey: String?

    init(
        breakdown: [OpenAIDashboardDailyBreakdown],
        now: Date = Date(),
        calendar: Calendar = .current,
        width: CGFloat)
    {
        self.breakdown = breakdown
        self.now = now
        self.calendar = calendar
        self.width = width
    }

    var body: some View {
        let summary = OpenAIDashboardDailyBreakdown.recentUsageSummary(
            from: self.breakdown,
            now: self.now,
            calendar: self.calendar)
        let model = Self.makeModel(from: summary.daily)
        let presentationState = Self.presentationState(
            hasSummary: !summary.daily.isEmpty,
            hasChartPoints: !model.points.isEmpty)
        VStack(alignment: .leading, spacing: 10) {
            MenuDetailHeading(title: L("Usage breakdown"), symbol: "chart.bar")
            if presentationState != .empty {
                HStack(spacing: 16) {
                    if presentationState == .chart {
                        MenuDistributionDial(slices: model.services.indices.map { index in
                            .init(value: model.totals[index], color: model.serviceColors[index])
                        }) {
                            Image(systemName: "chart.bar.fill").font(.title2)
                        }
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(String(format: L("Last %d days"), summary.historyDays))
                            .font(.subheadline).foregroundStyle(.secondary)
                        Text(Self.creditsString(summary.totalCredits)).font(.usageTotal)
                        Text(L("Today") + "  " + Self.creditsString(summary.todayCredits))
                            .font(.subheadline).monospacedDigit()
                    }
                }
                ForEach(model.services.indices, id: \.self) { index in
                    HStack {
                        Circle().fill(model.serviceColors[index]).frame(width: 9, height: 9)
                        Text(model.services[index]).lineLimit(1)
                        Spacer()
                        Text(Self.creditsString(model.totals[index])).font(.menuValue)
                    }
                    .accessibilityElement(children: .combine)
                }
            }

            if presentationState == .empty {
                Text(L("No usage breakdown data."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(L("No usage breakdown data available."))
            } else if presentationState == .chart {
                Chart {
                    ForEach(model.points) { point in
                        BarMark(
                            x: .value(L("Day"), point.date, unit: .day),
                            y: .value(L("Credits used"), point.creditsUsed),
                            width: .ratio(ChartBarHoverSelection.barWidthRatio))
                            .foregroundStyle(by: .value(L("Service"), point.service))
                    }
                }
                .chartForegroundStyleScale(domain: model.services, range: model.serviceColors)
                .chartYAxis(.hidden)
                .chartXAxis {
                    AxisMarks(values: model.axisDates) { value in
                        AxisGridLine().foregroundStyle(Color.clear)
                        AxisTick().foregroundStyle(Color.clear)
                        if let date = value.as(Date.self) {
                            AxisValueLabel(anchor: ChartAxisLabelLayout.barCenteredAnchor) {
                                ChartAxisLabelLayout.dateLabel(
                                    Text(date, format: .dateTime.month(.abbreviated).day()))
                            }
                        }
                    }
                }
                .chartXScale(range: .plotDimension(padding: ChartAxisLabelLayout.dateLabelEdgePadding))
                .chartLegend(.hidden)
                .frame(height: 100)
                .accessibilityLabel(L("Usage breakdown chart"))
                .accessibilityValue(String(
                    format: L("%d days of usage data across %d services"),
                    model.selectableDayDates.count,
                    model.services.count))
                .chartOverlay { proxy in
                    DailyBarChartOverlay(
                        proxy: proxy,
                        dates: model.selectableDayDates,
                        selectedKey: self.$selectedDayKey)
                }

                DailyBarChartDetailLines(detail: DailyBarChartDetailLines.detailLines(
                    dayKey: self.selectedDayKey ?? model.selectableDayDates.last?.key,
                    breakdownByDayKey: model.breakdownByDayKey,
                    primary: { "\($0): \($1)" }))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minWidth: self.width, maxWidth: .infinity, alignment: .leading)
    }

    static func presentationState(hasSummary: Bool, hasChartPoints: Bool) -> PresentationState {
        if hasChartPoints {
            return .chart
        }
        if hasSummary {
            return .totalsOnly
        }
        return .empty
    }

    private struct Model {
        let points: [Point]
        let breakdownByDayKey: [String: OpenAIDashboardDailyBreakdown]
        let selectableDayDates: [(key: String, date: Date)]
        let totals: [Double]
        let services: [String]
        let serviceColors: [Color]
        let axisDates: [Date]
    }

    private static func creditsString(_ credits: Double?) -> String {
        guard let credits, credits.isFinite else { return "—" }
        let value = credits.formatted(.number.precision(.fractionLength(0...2)))
        return "\(value) \(L("credits"))"
    }

    /// A totals-only feed has no breakdown. Mixed feeds need a slice for the unattributed days.
    static func includingUnattributedDays(
        _ days: [OpenAIDashboardDailyBreakdown]) -> [OpenAIDashboardDailyBreakdown]
    {
        guard days.contains(where: { !$0.services.isEmpty }) else { return days }
        return days.map { day in
            guard day.services.isEmpty, day.totalCreditsUsed > 0 else { return day }
            return OpenAIDashboardDailyBreakdown(
                day: day.day,
                services: [.init(service: L("Other"), creditsUsed: day.totalCreditsUsed)],
                totalCreditsUsed: day.totalCreditsUsed)
        }
    }

    private static func makeModel(from breakdown: [OpenAIDashboardDailyBreakdown]) -> Model {
        let sorted = Self.includingUnattributedDays(breakdown)
            .sorted { lhs, rhs in lhs.day < rhs.day }

        var points: [Point] = []
        points.reserveCapacity(sorted.count * 2)

        var breakdownByDayKey: [String: OpenAIDashboardDailyBreakdown] = [:]
        breakdownByDayKey.reserveCapacity(sorted.count)

        var selectableDayDates: [(key: String, date: Date)] = []
        selectableDayDates.reserveCapacity(sorted.count)

        var totals: [String: Double] = [:]

        for day in sorted {
            guard let date = DailyBarChartDetailLines.dateFromDayKey(day.day) else { continue }
            breakdownByDayKey[day.day] = day
            let previousCount = points.count
            for service in day.services where service.creditsUsed > 0 {
                totals[service.service, default: 0] += service.creditsUsed
                points.append(Point(date: date, service: service.service, creditsUsed: service.creditsUsed))
            }
            if points.count > previousCount {
                selectableDayDates.append((key: day.day, date: date))
            }
        }

        let services = totals.sorted {
            $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
        }.map(\.key)
        let colors = services.indices.map(MenuDistributionPalette.color)
        let axisDates = Self.axisDates(fromSortedDays: sorted)

        return Model(
            points: points,
            breakdownByDayKey: breakdownByDayKey,
            selectableDayDates: selectableDayDates,
            totals: services.map { totals[$0, default: 0] },
            services: services,
            serviceColors: colors,
            axisDates: axisDates)
    }

    private static func axisDates(fromSortedDays sortedDays: [OpenAIDashboardDailyBreakdown]) -> [Date] {
        guard let first = sortedDays.first, let last = sortedDays.last,
              let firstDate = DailyBarChartDetailLines.dateFromDayKey(first.day),
              let lastDate = DailyBarChartDetailLines.dateFromDayKey(last.day)
        else {
            return []
        }
        if Calendar.current.isDate(firstDate, inSameDayAs: lastDate) {
            return [firstDate]
        }
        return [firstDate, lastDate]
    }
}
