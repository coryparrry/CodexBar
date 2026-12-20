import SwiftUI

/// Uses only the privacy-filtered model for the currently displayed Codex account.
struct CodexFocusDetails: View {
    let model: UsageMenuCardView.Model
    let displayedIDs: Set<String>
    let hasCostHistory: Bool
    let costsSpanAccounts: Bool

    private var additionalMetrics: [UsageMenuCardView.Model.Metric] {
        self.model.metrics.filter { metric in
            guard !self.displayedIDs.contains(metric.id),
                  !["primary", "secondary"].contains(metric.id) else { return false }
            let used = metric.percentStyle == .used ? metric.percent : 100 - metric.percent
            return metric.statusText != nil || used > 0
        }
    }

    var body: some View {
        if let stale = self.model.lastKnownUsageText {
            Text(stale).font(.footnote).foregroundStyle(.secondary)
        }
        if !self.model.quotaSubscriptionNotes.isEmpty {
            self.notes(self.model.quotaSubscriptionNotes)
        }
        let dashboard = self.model.inlineUsageDashboard
        let hasDashboard = dashboard?.kpis.isEmpty == false
        if let dashboard, hasDashboard {
            self.activity(dashboard)
        } else if !self.model.supplementalUsageNotes.isEmpty {
            self.notes(self.model.supplementalUsageNotes)
        }
        let fallback = StatusItemController.costMenuVisibleDetailLines(
            provider: .codex, tokenUsage: self.model.tokenUsage, hasSubmenu: self.hasCostHistory)
        if !hasDashboard, !fallback.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text(self.costsSpanAccounts ? L("This Mac") : L("Cost")).font(.headline)
                self.notes(fallback).monospacedDigit()
            }
        } else if let error = self.model.tokenUsage?.errorLine, !error.isEmpty {
            Text(error).font(.footnote).foregroundStyle(.red)
        }
        if !self.model.providerDetails.isEmpty {
            ProviderDetailSectionsContent(
                sections: self.model.providerDetails,
                chartColor: self.model.progressColor,
                paceVisible: self.model.detailPaceVisible)
        }
        let metrics = self.additionalMetrics
        if !metrics.isEmpty || self.model.creditsText != nil || self.model.limitResetCredits != nil ||
            self.model.providerCost != nil
        {
            VStack(alignment: .leading, spacing: 10) {
                Divider()
                if let credits = self.model.creditsText {
                    self.row("creditcard", label: L("Credits"), value: credits, note: self.model.creditsHintText)
                }
                if let reset = self.model.limitResetCredits {
                    LimitResetCreditsContent(presentation: reset)
                }
                ForEach(metrics) { metric in
                    let symbol = metric.id == "code-review" ? "chevron.left.forwardslash.chevron.right" : "gauge"
                    self.row(
                        symbol,
                        label: metric.title,
                        value: metric.statusText ?? metric.percentLabel,
                        note: [metric.resetText, metric.detailText, metric.dailyTargetText]
                            .compactMap(\.self).joined(separator: " · "))
                }
                if let cost = self.model.providerCost {
                    ProviderCostContent(section: cost, progressColor: self.model.progressColor)
                }
            }
        }
    }

    private func activity(_ dashboard: InlineUsageDashboardModel) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(dashboard.chartTitle ?? dashboard.accessibilityLabel).font(.headline)
                Spacer(minLength: 4)
                if self.costsSpanAccounts {
                    Label(L("This Mac"), systemImage: "desktopcomputer")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(stride(from: 0, to: dashboard.kpis.count, by: 2)), id: \.self) { start in
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(start..<min(start + 2, dashboard.kpis.count), id: \.self) { index in
                            let kpi = dashboard.kpis[index]
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kpi.title).font(.subheadline).foregroundStyle(.secondary)
                                Text(kpi.value)
                                    .font(.system(index < 2 ? .title2 : .body, design: .rounded, weight: .semibold))
                                    .monospacedDigit()
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                if dashboard.points.contains(where: { ($0.value ?? 0) > 0 }) {
                    InlineUsageDashboardContent.MiniUsageBars(model: dashboard)
                        .frame(height: 58)
                }
            }
            .padding(12)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            if let previous = dashboard.quotaWindows.dropFirst().first {
                self.row(
                    "clock.arrow.circlepath",
                    label: previous.title,
                    value: previous.value,
                    note: [previous.range, previous.note].compactMap(\.self).joined(separator: " · "))
            }
            self.notes(dashboard.detailLines)
        }
    }

    private func notes(_ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(lines.indices, id: \.self) { index in
                Text(lines[index]).font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func row(_ symbol: String, label: String, value: String, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Image(systemName: symbol).frame(width: 17).foregroundStyle(.secondary).accessibilityHidden(true)
                Text(label)
                Spacer(minLength: 0)
                Text(value).monospacedDigit().fontWeight(.medium).multilineTextAlignment(.trailing)
            }
            if let note, !note.isEmpty {
                Text(note).font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 25)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
