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
    var hasCostHistory = false
    var costsSpanAccounts = false
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(ProviderDescriptorRegistry.descriptor(for: .codex).metadata.displayName)
                        .font(.system(size: 17, weight: .semibold))
                        .fixedSize()
                    if let plan = self.details?.planText, !plan.isEmpty {
                        Text(plan).font(.caption.weight(.semibold))
                            .lineLimit(1).padding(.horizontal, 7).padding(.vertical, 3)
                            .background(.quaternary, in: Capsule())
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
            if self.usage.lanes.isEmpty, !self.isError {
                Text(L("No data available")).foregroundStyle(.secondary)
            }
            if !self.usage.lanes.isEmpty {
                HStack(spacing: 18) {
                    self.rings
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(self.usage.lanes.indices, id: \.self) { index in
                            self.legend(self.usage.lanes[index], index: index)
                        }
                    }
                }
            }
            if let details {
                CodexFocusDetails(
                    model: details,
                    displayedIDs: Set(self.usage.lanes.map(\.metricID)),
                    hasCostHistory: self.hasCostHistory,
                    costsSpanAccounts: self.costsSpanAccounts)
            }
            if !self.recent.isEmpty {
                Divider()
                ForEach(self.recent) { item in
                    HStack {
                        if let icon = ProviderBrandIcon.image(for: item.id) {
                            Image(nsImage: icon).accessibilityHidden(true)
                        }
                        Text(ProviderDescriptorRegistry.descriptor(for: item.id).metadata.displayName)
                            .lineLimit(1)
                        Spacer()
                        Text(UsageFormatter.percentText(
                            item.window.remainingPercent, suffix: L("usage_percent_suffix_left")))
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var rings: some View {
        ZStack {
            ForEach(self.usage.lanes.indices, id: \.self) { index in
                let lane = self.usage.lanes[index]
                let stroke = StrokeStyle(lineWidth: self.usage.lanes.count == 1 ? 6 : 9, lineCap: .round)
                ZStack {
                    Circle().stroke(lane.color.opacity(0.16), style: stroke)
                    if lane.remaining > 0 {
                        Circle().trim(from: 0, to: lane.remaining / 100)
                            .stroke(lane.color.gradient, style: stroke)
                            .rotationEffect(.degrees(-90))
                    }
                }
                .padding(CGFloat(index) * 13 + 5)
            }
            if let icon = ProviderBrandIcon.image(for: .codex) {
                Image(nsImage: icon).resizable().scaledToFit().frame(width: 30, height: 30)
            }
        }
        .frame(width: self.ringSize, height: self.ringSize)
        .accessibilityHidden(true)
    }

    private var ringSize: CGFloat {
        self.usage.lanes.count == 1 ? 70 : 94
    }

    private func legend(_ lane: CodexFocusUsage.Lane, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: self.differentiate && index == 1 ? "square.fill" : "circle.fill")
                    .font(.system(size: 8)).foregroundStyle(lane.color).accessibilityHidden(true)
                Text(lane.label).fontWeight(.medium)
                Spacer(minLength: 0)
                Text(UsageFormatter.percentText(lane.remaining, suffix: L("usage_percent_suffix_left")))
                    .font(.system(.headline, design: .rounded)).monospacedDigit()
            }
            if let reset = UsageFormatter.resetLine(for: lane.window, style: self.resetStyle, now: self.now) {
                Text(reset).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    .padding(.leading, 14)
            }
            if let metric = self.details?.metrics.first(where: { $0.id == lane.metricID }) {
                let notes = [
                    metric.linePresentation(title: metric.title).metaText,
                    metric.detailText,
                    metric.dailyTargetText,
                ].compactMap(\.self).filter { !$0.isEmpty }
                if !notes.isEmpty {
                    Text(notes.joined(separator: " · ")).font(.footnote).monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 14)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
