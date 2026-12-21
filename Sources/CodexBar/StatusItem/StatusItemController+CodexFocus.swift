import AppKit
import Charts
import CodexBarCore
import SwiftUI

/// A rendered menu belongs to a specific account and display policy. Keep only the
/// reuse conditions here. The actual usage stays in the already hosted card.
struct PreparedCodexFocus {
    let renderedAt: Date
    let expiresAt: Date?
    let updatedAt: Date?
    let source: CodexActiveSource
    let owner: CodexAccountScopedRefreshGuard?
    let configRevision: UInt64
    let hidesPersonalInfo: Bool
    let dashboardAuthorized: Bool
    let recentUpdates: [UsageProvider: Date]

    func isCurrent(at date: Date) -> Bool {
        self.renderedAt <= date && (self.expiresAt.map { date < $0 } ?? true)
    }
}

extension StatusItemController {
    var usesCodexFocus: Bool {
        // Provider-specific by design: Focus requires an enabled Codex account source.
        self.settings.codexFocusMenu && self.store.enabledFirstPartyProvidersForDisplay().contains(.codex)
    }

    func codexFocusUsage(source: MenuBarUsageSource, now: Date = Date()) -> CodexFocusUsage {
        let usage = CodexFocusUsage(snapshot: source.snapshot, now: now)
        guard usage.lanes.isEmpty, !source.isFleet else { return usage }
        let projection = self.store.codexConsumerProjection(surface: .menuBar, snapshotOverride: source.snapshot)
        return CodexFocusUsage(snapshot: source.snapshot, now: now, monthly: projection.sourceRateWindow(for: .monthly))
    }

    func applyCodexFocusTitle(to button: NSStatusBarButton) -> Bool {
        let usage = self.codexFocusUsage(source: self.menuBarUsageSource(for: .codex))
        let signature = "codexFocus=" + usage.title
        let cached = self.lastAppliedMergedIconRenderSignature == signature
        if !cached {
            self.lastAppliedMergedIconRenderSignature = signature
            self.statusItem.length = NSStatusItem.variableLength
            button.image = nil
            button.imagePosition = .noImage
            button.attributedTitle = NSAttributedString(
                string: usage.title,
                attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)])
            button.setAccessibilityTitle(nil)
        }
        self.noteIconPerfRender(skipped: cached)
        return cached
    }

    func populateCodexFocusMenu(_ menu: NSMenu) {
        let now = Date()
        // Provider-specific by design: the Focus card must share the Codex icon’s local or Fleet source.
        let source = self.menuBarUsageSource(for: .codex)
        let usage = self.codexFocusUsage(source: source, now: now)
        let model = source.isFleet ? nil : self.menuCardModel(for: .codex)
        let status = self.menuBarFleetSourceDescription(for: .codex)
            ?? model?.subtitleText ?? L("Not fetched yet")
        var deadlines = usage.lanes.compactMap(\.window.resetsAt)
        var recentUpdates: [UsageProvider: Date] = [:]
        let recent = self.store.enabledFirstPartyProvidersForDisplay()
            .compactMap { provider -> CodexFocusCard.Recent? in
                guard provider != .codex,
                      let snapshot = self.store.menuBarSnapshot(for: provider.instanceID),
                      let window = CodexFocusUsage.recentWindow(snapshot, now: now)
                else { return nil }
                recentUpdates[provider] = snapshot.updatedAt
                if let reset = window.resetsAt { deadlines.append(reset) }
                if let minutes = window.windowMinutes {
                    deadlines.append(snapshot.updatedAt.addingTimeInterval(Double(minutes) * 60))
                }
                return CodexFocusCard.Recent(id: provider, window: window)
            }
        let web = source.isFleet ? nil : self.openAIWebContext(currentProvider: .codex, showAllAccounts: false)
        let plan = source.isFleet ? nil : self.codexInlinePlan(now: now)
        let costEnabled = !source.isFleet && self.settings.isCostUsageEffectivelyEnabled(for: .codex)
        // Web history is attached only when the live dashboard passed the account check.
        let dashboard = web?.hasUsageBreakdown == true || web?.hasCreditsHistory == true
            ? self.store.openAIDashboard : nil
        let usageDays = web?.hasUsageBreakdown == true
            ? OpenAIDashboardDailyBreakdown.removingSkillUsageServices(from: dashboard?.usageBreakdown ?? [])
            : []
        let creditDays = web?.hasCreditsHistory == true ? dashboard?.dailyBreakdown ?? [] : []
        // Provider-specific by design: only Codex scans can change the Focus card’s cost state.
        let card = CodexFocusCard(
            usage: usage,
            status: status,
            isError: model?.subtitleStyle == .error,
            recent: recent,
            resetStyle: self.settings.resetTimeDisplayStyle,
            now: now,
            details: model,
            plan: plan,
            waitingForCosts: costEnabled && self.store.tokenSnapshot(for: .codex) == nil,
            scanningCosts: costEnabled && self.store.tokenCostRefreshIsActive(for: .codex),
            costsSpanAccounts: model != nil &&
                self.store.tokenCostIsAccountAgnostic(for: .codex))
        (menu as? StatusItemMenu)?.preparedFocus = source.isFleet ? nil : PreparedCodexFocus(
            renderedAt: now,
            expiresAt: deadlines.min(),
            updatedAt: source.snapshot?.updatedAt,
            source: self.settings.codexActiveSource,
            owner: self.store.lastCodexUsagePublicationGuard,
            configRevision: self.settings.providerConfigRevision(for: .codex),
            hidesPersonalInfo: self.settings.hidePersonalInfo,
            dashboardAuthorized: self.store.openAIDashboardAttachmentAuthorized,
            recentUpdates: recentUpdates)
        let width: CGFloat = 336
        self.performMenuMutationWithoutAnimation {
            defer { self.flushHostedMenuRowRendering(in: menu) }
            self.lastMergedMenuContentSelection = nil
            menu.removeAllItems()
            menu.addItem(self.makeMenuCardItem(
                VStack(alignment: .leading, spacing: 0) {
                    card
                    if !usageDays.isEmpty {
                        CodexFocusWebSummary(title: L("Usage breakdown"), days: usageDays, now: now)
                    }
                    if !creditDays.isEmpty, creditDays != usageDays {
                        CodexFocusWebSummary(title: L("Credits history"), days: creditDays, now: now)
                    }
                },
                id: "codexFocus",
                width: width,
                containsInteractiveControls: plan != nil || model?.inlineUsageDashboard != nil))
            menu.addItem(.separator())
            if let web {
                self.addCodexFocusControls(
                    to: menu,
                    width: width,
                    model: model,
                    web: web,
                    exhausted: usage.lanes.first?.remaining == 0)
            }
            let meta = MenuDescriptor.metaSection(
                updateReady: self.updater.updateStatus.isUpdateReady,
                availableUpdateVersion: self.updater.updateStatus.availableVersion,
                isInstallingUpdate: self.updater.updateStatus.isInstalling)
            let entries = meta.entries.filter {
                if case .action(_, .about) = $0 { return false }
                return true
            }
            // Provider-specific by design: Focus actions and plan history belong to the displayed Codex account.
            self.addActionableSections(
                [.init(entries: entries)],
                to: menu,
                width: width,
                provider: .codex,
                focusSymbols: true)
        }
    }

    private func codexInlinePlan(now: Date) -> QuotaBurndownChartMenuView? {
        guard !self.store.shouldHidePlanUtilizationMenuItem(for: .codex) else { return nil }
        let (selection, snapshot) = self.usageHistorySource(for: .codex)
        guard !selection.histories.isEmpty else { return nil }
        let plan = QuotaBurndownChartMenuView(
            provider: .codex,
            histories: selection.histories,
            snapshot: snapshot,
            width: 0,
            referenceDate: now,
            tab: self.settings.planUsageChartTabs(for: .codex).burndown,
            focus: true)
        return plan.hasSeries ? plan : nil
    }

    private func addCodexFocusControls(
        to menu: NSMenu,
        width: CGFloat,
        model: UsageMenuCardView.Model?,
        web: OpenAIWebContext,
        exhausted: Bool)
    {
        // Provider-specific by design: the account switcher and credit actions target Codex.
        if let display = self.codexAccountMenuDisplay(for: .codex) {
            self.addSwitcher(self.makeCodexAccountSwitcherView(display: display, menu: menu, width: width), to: menu)
        }
        if web.canShowBuyCredits, exhausted || (model?.creditsRemaining ?? 0) > 0 {
            menu.addItem(self.makeBuyCreditsItem())
        }
        self.addStorageMenuCardSection(to: menu, provider: .codex, width: width)
        let descriptor = self.makeMenuDescriptor(provider: .codex, includeContextualActions: true)
        let actions = descriptor.codexFocusActions(
            needsAccount: model == nil || model?.subtitleStyle == .error || self.store.snapshot(for: .codex) == nil,
            hasIncident: self.store.status(for: .codex).map { $0.indicator != .none } ?? false)
        self.addActionableSections(actions, to: menu, width: width, provider: .codex, focusSymbols: true)
        if menu.items.last?.isSeparatorItem == false {
            menu.addItem(.separator())
        }
    }
}

extension MenuDescriptor {
    /// The summary already owns its app commands. Only surface account setup and service status when relevant.
    func codexFocusActions(needsAccount: Bool, hasIncident: Bool) -> [Section] {
        self.sections.compactMap { section in
            let entries = section.entries.filter { entry in
                switch entry {
                case .action(_, .dashboard), .action(_, .focusAgentSession), .submenu, .text:
                    true
                case .action(_, .addCodexAccount):
                    needsAccount
                case .action(_, .statusPage):
                    hasIncident
                default:
                    false
                }
            }
            guard entries.contains(where: \.isActionable) else { return nil }
            return Section(entries: entries)
        }
    }
}

extension MenuDescriptor.MenuAction {
    var codexFocusSymbol: String? {
        switch self {
        case .dashboard: "arrow.up.right.square"
        case .settings: "gearshape"
        case .quit: "power"
        case .statusPage: "waveform.path.ecg"
        case .addCodexAccount: "person.badge.plus"
        default: nil
        }
    }
}

struct CodexFocusWebSummary: View {
    let title: String
    let days: [OpenAIDashboardDailyBreakdown]
    let now: Date

    var body: some View {
        let summary = OpenAIDashboardDailyBreakdown.recentUsageSummary(from: self.days, now: self.now)
        if let total = summary.totalCredits {
            HStack(spacing: 12) {
                Chart(summary.daily, id: \.day) { day in
                    if let date = DailyBarChartDetailLines.dateFromDayKey(day.day) {
                        BarMark(
                            x: .value(L("Day"), date, unit: .day),
                            y: .value(L("Credits used"), day.totalCreditsUsed))
                            .foregroundStyle(LinearGradient(
                                colors: [.teal, .indigo],
                                startPoint: .top,
                                endPoint: .bottom))
                    }
                }
                .chartXAxis(.hidden).chartYAxis(.hidden)
                .frame(width: 85, height: 32)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(self.title).font(.subheadline).foregroundStyle(.secondary)
                    Text(L("Total (30d): %@ credits", UsageFormatter.creditsNumberString(from: total)))
                        .font(.menuValue)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .padding(.horizontal, UsageMenuCardLayout.horizontalPadding)
            .padding(.vertical, 4)
        }
    }
}
