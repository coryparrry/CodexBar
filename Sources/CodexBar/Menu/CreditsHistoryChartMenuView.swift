import Charts
import CodexBarCore
import SwiftUI

@MainActor
struct CreditsHistoryChartMenuView: View {
    private struct Point: Identifiable {
        let id: String
        let date: Date
        let creditsUsed: Double

        init(date: Date, creditsUsed: Double) {
            self.date = date
            self.creditsUsed = creditsUsed
            self.id = "\(Int(date.timeIntervalSince1970))-\(creditsUsed)"
        }
    }

    private let breakdown: [OpenAIDashboardDailyBreakdown]
    private let width: CGFloat
    @State private var selectedDayKey: String?

    init(breakdown: [OpenAIDashboardDailyBreakdown], width: CGFloat) {
        self.breakdown = breakdown
        self.width = width
    }

    var body: some View {
        let model = Self.makeModel(from: self.breakdown)
        VStack(alignment: .leading, spacing: 10) {
            MenuDetailHeading(title: L("Credits history"), symbol: "creditcard")
            if model.points.isEmpty {
                Text(L("No credits history data."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(L("No credits history data available."))
            } else {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(format: L("Last %d days"), 30)).font(.subheadline).foregroundStyle(.secondary)
                        Text(model.totalCreditsUsed?.formatted(.number.precision(.fractionLength(0...2))) ?? "—")
                            .font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                        Text(L("credits")).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let peak = Self.peakPoint(model: model) {
                        VStack(alignment: .trailing, spacing: 4) {
                            Label(L("Peak"), systemImage: "arrow.up.right").font(.subheadline)
                            Text(peak.creditsUsed.formatted(.number.precision(.fractionLength(0...2))))
                                .font(.usageTotal)
                            Text(peak.date, format: .dateTime.month(.abbreviated).day())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Chart {
                    ForEach(model.points) { point in
                        BarMark(
                            x: .value(L("Day"), point.date, unit: .day),
                            y: .value(L("Credits used"), point.creditsUsed),
                            width: .ratio(ChartBarHoverSelection.barWidthRatio))
                            .foregroundStyle(Self.barColor)
                            .cornerRadius(3)
                            .opacity(self.selectedDayKey == nil ||
                                model.pointsByDayKey[self.selectedDayKey ?? ""]?.date == point.date ? 1 : 0.4)
                    }
                }
                .chartYAxis(.hidden)
                .chartXAxis {
                    AxisMarks(values: model.axisDates) { value in
                        AxisGridLine().foregroundStyle(Color.clear)
                        AxisTick().foregroundStyle(Color.clear)
                        if let date = value.as(Date.self) {
                            AxisValueLabel(anchor: ChartAxisLabelLayout.barCenteredAnchor) {
                                ChartAxisLabelLayout.dateLabel(
                                    Text(date.formatted(.dateTime.month(.abbreviated).day())))
                            }
                        }
                    }
                }
                .chartXScale(range: .plotDimension(padding: ChartAxisLabelLayout.dateLabelEdgePadding))
                .chartLegend(.hidden)
                .frame(height: 98)
                .accessibilityLabel(L("Credits history chart"))
                .accessibilityValue(
                    model.points.isEmpty
                        ? L("No data")
                        : String(format: L("%d days of credits data"), model.points.count))
                .chartOverlay { proxy in
                    DailyBarChartOverlay(
                        proxy: proxy,
                        dates: model.selectableDayDates,
                        selectedKey: self.$selectedDayKey)
                }

                DailyBarChartDetailLines(detail: DailyBarChartDetailLines.detailLines(
                    dayKey: self.selectedDayKey ?? model.selectableDayDates.last?.key,
                    breakdownByDayKey: model.breakdownByDayKey,
                    primary: { String(format: L("%@: %@ credits"), $0, $1) }))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minWidth: self.width, maxWidth: .infinity, alignment: .leading)
    }

    private struct Model {
        let points: [Point]
        let breakdownByDayKey: [String: OpenAIDashboardDailyBreakdown]
        let pointsByDayKey: [String: Point]
        let selectableDayDates: [(key: String, date: Date)]
        let axisDates: [Date]
        let peakKey: String?
        let totalCreditsUsed: Double?
    }

    private static let barColor = LinearGradient(colors: [.teal, .indigo], startPoint: .top, endPoint: .bottom)
    private static func makeModel(from breakdown: [OpenAIDashboardDailyBreakdown]) -> Model {
        let sorted = breakdown.sorted { lhs, rhs in lhs.day < rhs.day }

        var points: [Point] = []
        points.reserveCapacity(sorted.count)

        var breakdownByDayKey: [String: OpenAIDashboardDailyBreakdown] = [:]
        breakdownByDayKey.reserveCapacity(sorted.count)

        var pointsByDayKey: [String: Point] = [:]
        pointsByDayKey.reserveCapacity(sorted.count)

        var dayDates: [(key: String, date: Date)] = []
        dayDates.reserveCapacity(sorted.count)

        var selectableDayDates: [(key: String, date: Date)] = []
        selectableDayDates.reserveCapacity(sorted.count)

        var totalCreditsUsed: Double = 0
        var peak: (key: String, creditsUsed: Double)?

        for day in sorted {
            guard let date = DailyBarChartDetailLines.dateFromDayKey(day.day) else { continue }
            breakdownByDayKey[day.day] = day
            dayDates.append((key: day.day, date: date))
            totalCreditsUsed += day.totalCreditsUsed
            if day.totalCreditsUsed > 0 {
                let point = Point(date: date, creditsUsed: day.totalCreditsUsed)
                points.append(point)
                pointsByDayKey[day.day] = point
                selectableDayDates.append((key: day.day, date: date))
                if let cur = peak {
                    if day.totalCreditsUsed > cur.creditsUsed { peak = (day.day, day.totalCreditsUsed) }
                } else {
                    peak = (day.day, day.totalCreditsUsed)
                }
            }
        }

        let axisDates: [Date] = {
            guard let first = dayDates.first?.date, let last = dayDates.last?.date else { return [] }
            if Calendar.current.isDate(first, inSameDayAs: last) { return [first] }
            return [first, last]
        }()

        return Model(
            points: points,
            breakdownByDayKey: breakdownByDayKey,
            pointsByDayKey: pointsByDayKey,
            selectableDayDates: selectableDayDates,
            axisDates: axisDates,
            peakKey: peak?.key,
            totalCreditsUsed: totalCreditsUsed > 0 ? totalCreditsUsed : nil)
    }

    private static func peakPoint(model: Model) -> Point? {
        guard let key = model.peakKey else { return nil }
        return model.pointsByDayKey[key]
    }
}
