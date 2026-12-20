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
    var plan: CodexFocusPlan?
    var waitingForCosts = false
    var scanningCosts = false
    var costsSpanAccounts = false
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    if let icon = ProviderBrandIcon.image(for: .codex) {
                        Image(nsImage: icon).accessibilityHidden(true)
                    }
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
            if self.usage.lanes.isEmpty, self.plan == nil, !self.isError {
                Text(L("No data available")).foregroundStyle(.secondary)
            }
            if !self.usage.lanes.isEmpty {
                self.allowance
            } else if let pace = self.plan?.pace {
                pace.padding(12).background(CodexFocusBackground())
            }
            if let details {
                CodexFocusDetails(
                    model: details,
                    displayedIDs: Set(self.usage.lanes.map(\.metricID)),
                    waitingForCosts: self.waitingForCosts,
                    scanningCosts: self.scanningCosts,
                    costsSpanAccounts: self.costsSpanAccounts)
            }
            if let history = self.plan?.history {
                Divider()
                history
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
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private var allowance: some View {
        let single = self.usage.lanes.count == 1
        return VStack(spacing: 8) {
            HStack(spacing: 14) {
                CodexAllowanceDial(usage: self.usage)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(self.usage.lanes.indices, id: \.self) { index in
                        self.legend(self.usage.lanes[index], index: index)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let pace = self.plan?.pace {
                Divider()
                pace
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, single ? 10 : 14)
        .background(CodexFocusBackground())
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
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let single = self.usage.lanes.count == 1
        ZStack {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                context.translateBy(x: center.x, y: center.y)
                for tick in 0..<60 {
                    let major = tick.isMultiple(of: 5)
                    let mark = CGRect(x: -0.5, y: -center.y, width: 1, height: major ? 4 : 2)
                    context.fill(Path(mark), with: .color(.primary.opacity(major ? 0.55 : 0.22)))
                    context.rotate(by: .degrees(6))
                }
            }
            ForEach(self.usage.lanes.indices, id: \.self) { index in
                self.arc(self.usage.lanes[index], single: single)
                    .padding(CGFloat(index) * 11 + 11)
            }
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
        .frame(width: 98, height: 98)
        .accessibilityHidden(true)
    }

    private func arc(_ lane: CodexFocusUsage.Lane, single: Bool) -> some View {
        let stroke = StrokeStyle(lineWidth: single ? 8 : 7, lineCap: .round)
        let end = self.scheme == .dark ? Color.mint : Color.teal
        let colors = single ? [Color.indigo, .blue, .cyan, end] : [lane.color.opacity(0.65), lane.color]
        let fraction = lane.remaining / 100
        return ZStack {
            Circle().stroke(.primary.opacity(0.1), style: stroke)
            if fraction > 0 {
                Circle().trim(from: 0, to: fraction)
                    .stroke(AngularGradient(
                        colors: colors,
                        center: .center,
                        startAngle: .zero,
                        endAngle: .degrees(360 * fraction)), style: stroke)
                    .rotationEffect(.degrees(-90))
                    .shadow(color: lane.color.opacity(0.24), radius: 3)
                Circle().fill(.white).frame(width: 4, height: 4)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .offset(y: -2)
                    .rotationEffect(.degrees(360 * fraction))
            }
        }
    }
}

struct CodexFocusBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
        let dark = self.scheme == .dark
        shape.fill(dark ? Color(red: 0.075, green: 0.105, blue: 0.2) : Color(red: 0.92, green: 0.95, blue: 1))
            .overlay {
                ZStack {
                    RadialGradient(
                        colors: [.indigo.opacity(dark ? 0.54 : 0.24), .clear],
                        center: .init(x: 0.04, y: 1.15),
                        startRadius: 3,
                        endRadius: 180)
                    RadialGradient(
                        colors: [.cyan.opacity(dark ? 0.32 : 0.18), .clear],
                        center: .init(x: 0.92, y: -0.32),
                        startRadius: 0,
                        endRadius: 155)
                }
                .clipShape(shape)
            }
            .overlay(shape.strokeBorder(.primary.opacity(0.09), lineWidth: 0.75))
    }
}

/// Both charts use the same local account selection. Remote cards never receive this content.
@MainActor
struct CodexFocusPlan {
    let pace: QuotaBurndownChartMenuView?
    let history: PlanUtilizationHistoryChartMenuView?

    init?(
        histories: [PlanUtilizationSeriesHistory],
        snapshot: UsageSnapshot?,
        now: Date,
        paceTab: PlanUsageChartTab = .init(),
        historyTab: PlanUsageChartTab = .init())
    {
        let pace = QuotaBurndownChartMenuView(
            provider: .codex,
            histories: histories,
            snapshot: snapshot,
            width: 0,
            referenceDate: now,
            tab: paceTab,
            focus: true)
        let history = PlanUtilizationHistoryChartMenuView(
            provider: .codex,
            histories: histories,
            snapshot: snapshot,
            width: 0,
            referenceDate: now,
            tab: historyTab,
            focus: true)
        guard pace.hasSeries || !history.visibleSeries.isEmpty else { return nil }
        self.pace = pace.hasSeries ? pace : nil
        self.history = history.visibleSeries.isEmpty ? nil : history
    }
}
