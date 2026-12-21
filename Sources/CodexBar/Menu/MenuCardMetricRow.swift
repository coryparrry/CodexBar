import CodexBarCore
import SwiftUI

struct MetricRow: View {
    let metric: UsageMenuCardView.Model.Metric
    let layoutMetric: UsageMenuCardView.Model.Metric
    let title: String
    let progressColor: Color
    var isRetainedMeasurement = false
    var compact = false
    @Environment(\.menuItemHighlighted) private var isHighlighted

    /// Synthetic credit lanes refresh independently of quota measurements.
    var barTint: Color {
        (self.metric.retainedMeasurementOverride ?? (self.isRetainedMeasurement && !self.metric.isSyntheticCreditLane))
            ? UsageMenuCardView.Model.staleProgressColor : self.progressColor
    }

    var usesRing: Bool {
        self.metric.usesMenuRing && self.layoutMetric.usesMenuRing
    }

    var body: some View {
        let presentation = self.metric.linePresentation(title: self.title)
        let layoutPresentation = self.layoutMetric.linePresentation(title: self.title)
        VStack(alignment: .leading, spacing: 6) {
            if let statusText = self.metric.statusText {
                Text(self.title)
                    .font(.body)
                    .fontWeight(.medium)
                Text(statusText)
                    .font(.footnote)
                    .foregroundStyle(MenuHighlightStyle.secondary(self.isHighlighted))
                    .lineLimit(1)
            } else {
                let header = MetricRowHeader(
                    title: self.title,
                    layoutTitle: self.title,
                    resetText: self.compact ? nil : presentation.resetText,
                    layoutResetText: self.compact ? nil : layoutPresentation.resetText,
                    isHighlighted: self.isHighlighted,
                    percentText: self.metric.percentLabel,
                    layoutPercentText: self.layoutMetric.percentLabel)
                if self.usesRing {
                    HStack(spacing: 8) {
                        MenuQuotaRing(percent: self.metric.percent, tint: self.barTint)
                            .frame(width: 22, height: 22)
                        header
                    }
                    .accessibilityElement(children: .combine)
                } else {
                    header
                    UsageProgressBar(
                        percent: self.metric.percent,
                        tint: self.barTint,
                        accessibilityLabel: self.metric.percentStyle.accessibilityLabel,
                        pacePercent: self.metric.pacePercent,
                        paceOnTop: self.metric.paceOnTop,
                        warningMarkerPercents: self.metric.warningMarkerPercents,
                        workdayMarkerPercents: self.metric.workdayMarkerPercents,
                        workdayTickAppearance: self.metric.workdayTickAppearance)
                }
                if !self.compact, let layoutMetaText = layoutPresentation.metaText {
                    self.layoutPreservingText(
                        presentation.metaText,
                        layoutText: layoutMetaText,
                        lineLimit: 2)
                }
                if !self.compact, let layoutDetailText = self.layoutMetric.detailText {
                    self.layoutPreservingText(
                        self.metric.detailText,
                        layoutText: layoutDetailText,
                        lineLimit: 1)
                }
                if !self.compact, let layoutTarget = self.layoutMetric.dailyTargetText {
                    self.layoutPreservingText(self.metric.dailyTargetText, layoutText: layoutTarget, lineLimit: 2)
                }
            }
        }
        .help(self.metric.helpText ?? "")
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, self.metric.cardStyle ? 6 : 0)
        .overlay(alignment: .top) {
            if self.metric.cardStyle { Divider() }
        }
    }

    private func layoutPreservingText(
        _ text: String?,
        layoutText: String,
        lineLimit: Int) -> some View
    {
        Text(layoutText)
            .monospacedDigit()
            .font(.footnote)
            .lineLimit(lineLimit)
            .fixedSize(horizontal: false, vertical: true)
            .hidden()
            // Freeze the measured height, but let updates use the entire metric row width.
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topLeading) {
                if let text, !text.isEmpty {
                    Text(text)
                        .monospacedDigit()
                        .font(.footnote)
                        .foregroundStyle(MenuHighlightStyle.secondary(self.isHighlighted))
                        .lineLimit(lineLimit)
                        .truncationMode(.tail)
                }
            }
            .clipped()
    }
}

extension UsageMenuCardView.Model.Metric {
    /// Keep the linear scale for comparisons and synthetic credit measurements.
    var usesMenuRing: Bool {
        self.statusText == nil && !self.isSyntheticCreditLane && self.pacePercent == nil &&
            self.warningMarkerPercents.isEmpty && self.workdayMarkerPercents.isEmpty
    }
}

/// Keep the measured presentation until the menu closes, even when a refresh removes a marker.
struct MenuQuotaPair: View {
    typealias Metric = UsageMenuCardView.Model.Metric
    let model: UsageMenuCardView.Model
    @Environment(\.menuItemHighlighted) private var highlighted

    nonisolated static func supports(_ metrics: [Metric]) -> Bool {
        metrics.count == 2 && metrics.allSatisfy {
            $0.usesMenuRing && !$0.cardStyle && (0...100).contains($0.percent) &&
                $0.detailText == nil && $0.dailyTargetText == nil &&
                $0.linePresentation(title: $0.title).metaText == nil
        }
    }

    private func color(_ index: Int) -> Color {
        if self.highlighted { return MenuHighlightStyle.selectionText }
        if self.model.metrics[index].retainedMeasurementOverride ?? self.model.showsRetainedMeasurement {
            return UsageMenuCardView.Model.staleProgressColor
        }
        if let custom = ProviderAccentPalette.override(for: self.model.provider) {
            return Color(red: custom.red, green: custom.green, blue: custom.blue)
                .opacity(index == 0 ? 1 : 0.7)
        }
        return index == 0 ? .teal : .indigo
    }

    var body: some View {
        HStack(spacing: 12) {
            UsageDial(rings: self.model.metrics.indices.map {
                .init(percent: self.model.metrics[$0].percent, color: self.color($0))
            }) {
                if let icon = ProviderBrandIcon.image(for: self.model.provider) {
                    Image(nsImage: icon).resizable().scaledToFit().frame(width: 22, height: 22)
                } else {
                    Image(systemName: "gauge")
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(self.model.metrics.indices, id: \.self) { index in
                    let metric = self.model.metrics[index]
                    let title = UsageMenuCardView.popupMetricTitle(provider: self.model.provider, metric: metric)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Image(systemName: index == 0 ? "circle.fill" : "circle")
                                .font(.system(size: 9, weight: .bold)).foregroundStyle(self.color(index))
                            Text(title).font(.headline)
                            Spacer(minLength: 0)
                            Text(metric.percentLabel).font(.menuValue).layoutPriority(1)
                        }
                        if let reset = metric.linePresentation(title: title).resetText {
                            Text(reset).font(.subheadline)
                                .foregroundStyle(MenuHighlightStyle.secondary(self.highlighted))
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .accessibilityElement(children: .combine)
                    .help(metric.helpText ?? title)
                }
            }
        }
    }
}
