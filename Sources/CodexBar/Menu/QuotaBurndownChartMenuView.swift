import Charts
import CodexBarCore
import SwiftUI

@MainActor
struct QuotaBurndownChartMenuView: View {
    private struct Series: Identifiable {
        let id: String
        let title: String
        let model: QuotaBurndownModel
        let lastKnownUsageMessage: String
        let stale: Bool
    }

    private let series: [Series]
    private let focus: Bool
    private let width: CGFloat
    private let color: Color

    @State private var tab: PlanUsageChartTab

    init(
        provider: UsageProvider,
        histories: [PlanUtilizationSeriesHistory],
        snapshot: UsageSnapshot? = nil,
        width: CGFloat,
        referenceDate: Date = Date(),
        tab: PlanUsageChartTab = .init(),
        focus: Bool = false)
    {
        self.focus = focus
        self._tab = State(initialValue: tab)
        // Provider-specific by design: Antigravity reports same-reset corrections as large as 2.27 percentage points.
        let usageDecreaseTolerance: Double = provider == .antigravity ? 2.5 : 0
        // Cadence-less pool observations cannot render a burndown curve.
        let usesObservations = provider == .antigravity && UsageStore.antigravityHistoryUsesObservations(
            snapshot: snapshot, histories: histories)
        let visible = usesObservations
            ? []
            : PlanUtilizationHistoryChartMenuView.visibleSeries(
                histories: histories, provider: provider, snapshot: nil)
        self.series = visible.compactMap { series in
            let history = series.history
            guard [.session, .weekly, .monthly, .opus, .antigravityClaudeGPTSession, .antigravityClaudeGPTWeekly]
                .contains(history.name),
                let latest = history.entries.last,
                let reset = latest.resetsAt,
                latest.capturedAt <= referenceDate,
                reset > referenceDate
            else { return nil }
            let window = ProviderDescriptorRegistry.descriptor(for: provider).pace.resolvedResetWindowForPace(
                RateWindow(
                    usedPercent: latest.usedPercent,
                    windowMinutes: history.windowMinutes,
                    resetsAt: reset,
                    resetDescription: nil))
            guard let model = QuotaBurndownModel(
                history: history,
                window: window,
                now: latest.capturedAt,
                usageDecreaseTolerance: usageDecreaseTolerance)
            else { return nil }
            return Series(
                id: series.id,
                title: series.title,
                model: model,
                lastKnownUsageMessage: LastKnownUsagePresentation.message(
                    capturedAt: latest.capturedAt,
                    now: referenceDate),
                stale: referenceDate.timeIntervalSince(latest.capturedAt) > 900)
        }
        self.width = width
        let accent = ProviderAccentPalette.color(for: provider)
        self.color = Color(red: accent.red, green: accent.green, blue: accent.blue)
    }

    var body: some View {
        let selected = self.tab.selected(in: self.series)

        VStack(alignment: .leading, spacing: 10) {
            if self.series.count > 1 {
                Picker(selection: Binding(
                    get: { selected?.id ?? "" },
                    set: { self.tab.select($0) }))
                {
                    ForEach(self.series) { series in
                        Text(series.title).tag(series.id)
                    }
                } label: {
                    EmptyView()
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(self.series.count > 3 ? .small : .regular)
            }

            if self.focus, let selected {
                self.focusChart(selected)
                if selected.stale {
                    Text(selected.lastKnownUsageMessage).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if let selected {
                MenuDetailHeading(title: L("Plan Usage"), symbol: "chart.xyaxis.line")
                Chart {
                    ForEach(selected.model.ideal, id: \.date) { point in
                        LineMark(
                            x: .value("Time", point.date),
                            y: .value(L("Usage remaining"), point.remainingPercent),
                            series: .value("Series", "Ideal"))
                            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    }
                    ForEach(selected.model.samples, id: \.date) { point in
                        LineMark(
                            x: .value("Time", point.date),
                            y: .value(L("Usage remaining"), point.remainingPercent),
                            series: .value("Series", "Observed"))
                            .foregroundStyle(self.color)
                            .lineStyle(StrokeStyle(lineWidth: 2.3, lineCap: .round))
                    }
                    if let current = selected.model.samples.last {
                        PointMark(
                            x: .value("Time", current.date),
                            y: .value(L("Usage remaining"), current.remainingPercent))
                            .foregroundStyle(self.color)
                            .symbolSize(35)
                    }
                }
                .chartXScale(domain: selected.model.start...selected.model.reset)
                .chartYScale(domain: 0...100)
                .chartYAxis {
                    AxisMarks(values: [0, 50, 100])
                }
                .chartXAxis(.hidden)
                .chartLegend(.hidden)
                .frame(height: 130)
                .accessibilityLabel(L("Usage remaining"))

                HStack {
                    self.axisLabel(for: selected.model.start, model: selected.model, alignment: .leading)
                    Spacer()
                    self.axisLabel(for: selected.model.reset, model: selected.model, alignment: .trailing)
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if let remaining = selected.model.samples.last?.remainingPercent {
                    Text("\(remaining.formatted(.number.precision(.fractionLength(0))))% \(L("Usage remaining"))")
                        .font(.menuValue)
                }
                Text(selected.lastKnownUsageMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(L("No data"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 146)
            }
        }
        .padding(.horizontal, self.focus ? 0 : 16)
        .padding(.vertical, self.focus ? 0 : 10)
        .frame(minWidth: self.width, maxWidth: .infinity, alignment: .topLeading)
        .codexBarLocalized()
    }

    private func focusChart(_ series: Series) -> some View {
        let model = series.model
        let accent = LinearGradient(colors: [.indigo, .cyan, .mint], startPoint: .leading, endPoint: .trailing)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(L("Plan Usage")).font(.subheadline.bold())
                if self.series.count == 1 {
                    Text(series.title).foregroundStyle(.secondary)
                }
                Spacer()
                Rectangle().frame(width: 6, height: 1)
                Rectangle().frame(width: 6, height: 1)
                Text(L("display_mode_pace"))
            }
            .font(.caption)
            Chart {
                ForEach(model.ideal, id: \.date) { point in
                    LineMark(
                        x: .value("Time", point.date),
                        y: .value(L("Usage remaining"), point.remainingPercent),
                        series: .value("Series", "Ideal"))
                        .foregroundStyle(Color.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                ForEach(model.samples, id: \.date) { point in
                    AreaMark(x: .value("Time", point.date), y: .value(L("Usage remaining"), point.remainingPercent))
                        .foregroundStyle(LinearGradient(
                            colors: [.cyan.opacity(0.3), .cyan.opacity(0.01)],
                            startPoint: .top,
                            endPoint: .bottom))
                        .accessibilityHidden(true)
                    LineMark(
                        x: .value("Time", point.date),
                        y: .value(L("Usage remaining"), point.remainingPercent),
                        series: .value("Series", "Observed"))
                        .foregroundStyle(accent)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
                if let last = model.samples.last {
                    PointMark(x: .value("Time", last.date), y: .value(L("Usage remaining"), last.remainingPercent))
                        .foregroundStyle(.cyan)
                        .symbolSize(55)
                }
            }
            .chartXScale(domain: model.start...model.reset, range: .plotDimension(padding: 4))
            .chartYScale(domain: 0...100, range: .plotDimension(padding: 5))
            .chartYAxis {
                AxisMarks(position: .trailing, values: [0, 50, 100]) { tick in
                    AxisGridLine().foregroundStyle(.primary.opacity(0.09))
                    AxisValueLabel {
                        if let percent = tick.as(Double.self) {
                            Text(UsageFormatter.percentString(percent)).font(.caption2)
                        }
                    }
                }
            }
            .chartXAxis(.hidden)
            .chartLegend(.hidden)
            .frame(height: 60)
            .accessibilityLabel(L("Usage remaining"))
            HStack {
                Text(self.focusDate(model.start, model: model))
                Spacer()
                Text(self.focusDate(model.reset, model: model))
            }
            .font(.caption).monospacedDigit()
        }
        .help(series.lastKnownUsageMessage)
    }

    private func focusDate(_ date: Date, model: QuotaBurndownModel) -> String {
        let time = Date.FormatStyle.dateTime.hour().minute()
        let style = model.reset.timeIntervalSince(model.start) >= 86400 ? time.month(.abbreviated).day() : time
        return date.formatted(style.locale(codexBarLocalizedLocale()))
    }

    var hasSeries: Bool {
        !self.series.isEmpty
    }

    private func axisLabel(
        for date: Date,
        model: QuotaBurndownModel,
        alignment: HorizontalAlignment) -> some View
    {
        VStack(alignment: alignment, spacing: 2) {
            if model.reset.timeIntervalSince(model.start) >= 86400 {
                Text(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()
                        .locale(codexBarLocalizedLocale())))
            }
            Text(date.formatted(.dateTime.hour().minute().locale(codexBarLocalizedLocale())))
        }
        .accessibilityElement(children: .combine)
    }

    #if DEBUG
    var _seriesTitlesForTesting: [String: String] {
        Dictionary(uniqueKeysWithValues: self.series.map { ($0.id, $0.title) })
    }

    var _seriesSampleCountsForTesting: [String: Int] {
        Dictionary(uniqueKeysWithValues: self.series.map { ($0.id, $0.model.samples.count) })
    }

    var _seriesLastKnownMessagesForTesting: [String: String] {
        Dictionary(uniqueKeysWithValues: self.series.map { ($0.id, $0.lastKnownUsageMessage) })
    }

    var _seriesStartsForTesting: [String: Date] {
        Dictionary(uniqueKeysWithValues: self.series.map { ($0.id, $0.model.start) })
    }

    var _seriesRemainingForTesting: [String: Double] {
        Dictionary(uniqueKeysWithValues: self.series.compactMap { series in
            series.model.samples.last.map { (series.id, $0.remainingPercent) }
        })
    }
    #endif
}
