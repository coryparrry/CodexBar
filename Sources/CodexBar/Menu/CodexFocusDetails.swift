import SwiftUI

/// Uses only the privacy-filtered model for the currently displayed Codex account.
struct CodexFocusDetails: View {
    let model: UsageMenuCardView.Model
    let displayedIDs: Set<String>
    let waitingForCosts: Bool
    let scanningCosts: Bool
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
        } else if self.waitingForCosts {
            Label(
                self.scanningCosts ? L("codex_workspaces_scanning_logs") : L("No cost history data."),
                systemImage: "chart.xyaxis.line")
                .font(.subheadline).foregroundStyle(.secondary)
        } else if !self.model.supplementalUsageNotes.isEmpty {
            self.notes(self.model.supplementalUsageNotes)
        }
        // Provider-specific by design: use the Codex cost fallback when Focus has no dashboard.
        let fallback = StatusItemController.costMenuVisibleDetailLines(
            provider: .codex, tokenUsage: self.model.tokenUsage, hasSubmenu: false)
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
        let hideCredits = self.model.creditsRemaining == 0 && self.model.creditsHintText?.isEmpty != false
        let credits = hideCredits ? nil : self.model.creditsText
        if !metrics.isEmpty || credits != nil || self.model.limitResetCredits != nil ||
            self.model.providerCost != nil
        {
            VStack(alignment: .leading, spacing: 10) {
                Divider()
                if let credits {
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
        VStack(alignment: .leading, spacing: 11) {
            Divider()
            CodexSpendTrend(dashboard: dashboard, costsSpanAccounts: self.costsSpanAccounts)
            if dashboard.codexCostRows.isEmpty {
                ForEach(dashboard.kpis.indices, id: \.self) { index in
                    let kpi = dashboard.kpis[index]
                    LabeledContent(kpi.title) { Text(kpi.value).font(.menuValue) }
                }
            } else {
                let start = dashboard.points.contains { $0.value != nil } ? 1 : 0
                HStack(alignment: .top, spacing: 8) {
                    ForEach(dashboard.codexCostRows.indices.dropFirst(start), id: \.self) { index in
                        let row = dashboard.codexCostRows[index]
                        let alignment: HorizontalAlignment = switch index {
                        case start: .leading
                        case dashboard.codexCostRows.count - 1: .trailing
                        default: .center
                        }
                        VStack(alignment: alignment, spacing: 3) {
                            Text(row.period).font(.subheadline).foregroundStyle(.secondary)
                            Text(row.cost)
                                .font(.system(size: 16, weight: .semibold, design: .rounded))
                                .minimumScaleFactor(0.78)
                            Text(L("%@ tokens", row.tokens)).font(.caption).foregroundStyle(.secondary)
                        }
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .top))
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if let previous = dashboard.quotaWindows.dropFirst().first {
                self.row(
                    "clock.arrow.circlepath",
                    label: previous.title,
                    value: previous.value,
                    note: [previous.range, previous.note].compactMap(\.self).joined(separator: " · "))
            }
            self.notes(Self.compactNotes(dashboard.detailLines))
        }
        .help(dashboard.detailLines.joined(separator: "\n"))
    }

    static func compactNotes(_ lines: [String]) -> [String] {
        let partial = L("Partial local history · recorded token subtotal")
        let estimate = L("codex_api_estimate_hint")
        return lines.compactMap { line in
            if line == partial, lines.contains(estimate) { return nil }
            if line == estimate {
                let source = L("codex_workspaces_estimated_local_logs")
                return lines.contains(partial) ? L("codex_workspaces_partial_data") + " · " + source : source
            }
            return line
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
                Text(label).font(.headline)
                Spacer(minLength: 0)
                Text(value).font(.menuValue).multilineTextAlignment(.trailing)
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
