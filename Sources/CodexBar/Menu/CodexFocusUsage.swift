import CodexBarCore
import SwiftUI

struct CodexFocusUsage {
    struct Lane {
        let metricID: String
        let label: String
        let window: RateWindow
        let color: Color

        var remaining: Double {
            min(100, max(0, self.window.remainingPercent))
        }
    }

    let lanes: [Lane]
    let title: String

    init(snapshot: UsageSnapshot?, now: Date = Date(), monthly: RateWindow? = nil) {
        // Provider-specific by design: the dial maps Codex session and weekly quotas to separate rings.
        let windows = MenuBarLayoutSemanticWindowResolver.windows(provider: .codex, snapshot: snapshot)
        let primary = snapshot?.primary
        let secondary = snapshot?.secondary
        let session = Self.valid(windows.session ?? (primary?.windowMinutes == nil ? primary : nil), now: now)
        let weekly = Self.valid(windows.weekly ?? (secondary?.windowMinutes == nil ? secondary : nil), now: now)
        var lanes: [Lane] = []
        // An exhausted weekly quota blocks a fresh session until the weekly reset.
        if let session, weekly?.remainingPercent != 0 {
            lanes.append(Lane(metricID: "primary", label: L("Session"), window: session, color: .teal))
        }
        if let weekly, weekly.usedPercent > 0 || session == nil {
            lanes.append(Lane(metricID: "secondary", label: L("Weekly"), window: weekly, color: .indigo))
        }
        if lanes.isEmpty, let monthly = Self.valid(monthly, now: now) {
            lanes.append(Lane(metricID: "monthly", label: L("Monthly"), window: monthly, color: .teal))
        }
        self.lanes = lanes
        self.title = lanes.first.map { UsageFormatter.percentString($0.remaining) } ?? "—"
    }

    private static func valid(_ window: RateWindow?, now: Date) -> RateWindow? {
        guard let window, !window.isSyntheticPlaceholder, window.usedPercent.isFinite,
              window.resetsAt.map({ $0 > now }) != false else { return nil }
        return window
    }

    static func recentWindow(_ snapshot: UsageSnapshot?, now: Date) -> RateWindow? {
        guard let snapshot, snapshot.updatedAt <= now else { return nil }
        // A fetch timestamp alone says nothing about use. Require a nonempty, still-current short quota.
        return [snapshot.primary, snapshot.secondary, snapshot.tertiary].compactMap { self.valid($0, now: now) }
            .first { window in
                guard window.usedPercent > 0, let minutes = window.windowMinutes,
                      (1...10080).contains(minutes) else { return false }
                return now.timeIntervalSince(snapshot.updatedAt) < Double(minutes) * 60
            }
    }
}

struct CodexFocusCard: View {
    struct Recent: Identifiable {
        let id: UsageProvider
        let window: RateWindow
    }

    let usage: CodexFocusUsage
    let status: String
    let isError: Bool
    let recent: [Recent]
    let resetStyle: ResetTimeDisplayStyle
    let now: Date
    var details: UsageMenuCardView.Model?
    var plan: QuotaBurndownChartMenuView?
    var waitingForCosts = false
    var scanningCosts = false
    var costsSpanAccounts = false
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    // Provider-specific by design: the Focus header identifies Codex even with other recent activity.
                    if let icon = ProviderBrandIcon.image(for: .codex) {
                        Image(nsImage: icon).accessibilityHidden(true)
                    }
                    Text(ProviderDescriptorRegistry.descriptor(for: .codex).metadata.displayName)
                        .font(.usageHeading)
                        .fixedSize()
                    if let plan = self.details?.planText, !plan.isEmpty {
                        Text(plan).lineLimit(1).usageBadge()
                    }
                    Spacer(minLength: 0)
                    if !self.isError {
                        Text(self.status).font(.subheadline).foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let email = self.details?.email, !email.isEmpty {
                    Text(email).font(.subheadline).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            if self.isError {
                Text(self.status).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if self.usage.lanes.isEmpty, self.plan == nil, !self.isError {
                Text(L("No data available")).foregroundStyle(.secondary)
            }
            if !self.usage.lanes.isEmpty {
                self.allowance
            }
            if let plan {
                Divider()
                plan
            }
            if let details {
                CodexFocusDetails(
                    model: details,
                    displayedIDs: Set(self.usage.lanes.map(\.metricID)),
                    waitingForCosts: self.waitingForCosts,
                    scanningCosts: self.scanningCosts,
                    costsSpanAccounts: self.costsSpanAccounts)
            }
            if !self.recent.isEmpty {
                Divider()
                ForEach(self.recent) { item in
                    HStack(spacing: 8) {
                        MenuQuotaRing(percent: item.window.remainingPercent, tint: .teal)
                            .frame(width: 28, height: 28)
                            .overlay {
                                if let icon = ProviderBrandIcon.image(for: item.id) {
                                    Image(nsImage: icon).resizable().scaledToFit()
                                        .frame(width: 15, height: 15).accessibilityHidden(true)
                                }
                            }
                        Text(ProviderDescriptorRegistry.descriptor(for: item.id).metadata.displayName)
                            .font(.headline).lineLimit(1)
                        Spacer()
                        Text(UsageFormatter.percentText(
                            item.window.remainingPercent, suffix: L("usage_percent_suffix_left")))
                            .font(.menuValue)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(.horizontal, UsageMenuCardLayout.horizontalPadding)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private var allowance: some View {
        HStack(spacing: 14) {
            CodexAllowanceDial(usage: self.usage)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(self.usage.lanes.indices, id: \.self) { index in
                    self.legend(self.usage.lanes[index], index: index)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func legend(_ lane: CodexFocusUsage.Lane, index: Int) -> some View {
        let single = self.usage.lanes.count == 1
        let value = UsageFormatter.percentText(lane.remaining, suffix: L("usage_percent_suffix_left"))
        return VStack(alignment: .leading, spacing: single ? 5 : 2) {
            HStack(spacing: 6) {
                if !single {
                    Image(systemName: self.differentiate && index == 1 ? "square.fill" : "circle.fill")
                        .font(.system(size: 8)).foregroundStyle(lane.color).accessibilityHidden(true)
                }
                Text(lane.label).font(single ? .title3.bold() : .headline)
                    .accessibilityValue(single ? value : "")
                if !single {
                    Spacer(minLength: 0)
                    Text(value).font(.system(.headline, design: .rounded)).monospacedDigit()
                }
            }
            if let reset = UsageFormatter.resetLine(for: lane.window, style: self.resetStyle, now: self.now) {
                Label(reset, systemImage: "clock")
                    .font(.subheadline).monospacedDigit()
            }
            if let metric = self.details?.metrics.first(where: { $0.id == lane.metricID }) {
                let notes = [
                    metric.linePresentation(title: metric.title).metaText,
                    metric.detailText,
                    metric.dailyTargetText,
                ].compactMap(\.self).filter { !$0.isEmpty }
                if !notes.isEmpty {
                    Text(notes.joined(separator: " · ")).font(.footnote).monospacedDigit()
                        .foregroundStyle(.primary.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct CodexAllowanceDial: View {
    let usage: CodexFocusUsage

    var body: some View {
        let single = self.usage.lanes.count == 1
        UsageDial(rings: self.usage.lanes.map { .init(percent: $0.remaining, color: $0.color) }) {
            // Provider-specific by design: the multi-ring dial uses the Codex mark to avoid favoring one quota.
            if single {
                VStack(spacing: -1) {
                    Text(self.usage.title).font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                    Text(L("usage_percent_suffix_left")).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }
                .frame(width: 58)
            } else if let icon = ProviderBrandIcon.image(for: .codex) {
                Image(nsImage: icon)
            }
        }
    }
}
