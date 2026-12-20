import AppKit
import CodexBarCore

extension StatusItemController {
    var usesCodexFocus: Bool {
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
        let source = self.menuBarUsageSource(for: .codex)
        let usage = self.codexFocusUsage(source: source, now: now)
        let model = source.isFleet ? nil : self.menuCardModel(for: .codex)
        let status = self.menuBarFleetSourceDescription(for: .codex)
            ?? model?.subtitleText ?? L("Not fetched yet")
        let recent = self.store.enabledFirstPartyProvidersForDisplay()
            .compactMap { provider -> CodexFocusCard.Recent? in
                guard provider != .codex,
                      let snapshot = self.store.menuBarSnapshot(for: provider.instanceID),
                      let window = CodexFocusUsage.recentWindow(snapshot, now: now)
                else { return nil }
                return CodexFocusCard.Recent(id: provider, window: window)
            }
        let web = source.isFleet ? nil : self.openAIWebContext(currentProvider: .codex, showAllAccounts: false)
        let card = CodexFocusCard(
            usage: usage,
            status: status,
            isError: model?.subtitleStyle == .error,
            recent: recent,
            resetStyle: self.settings.resetTimeDisplayStyle,
            now: now,
            details: model,
            hasCostHistory: web?.hasCostHistory == true,
            costsSpanAccounts: model != nil &&
                self.store.tokenCostIsAccountAgnostic(for: .codex))
        let width: CGFloat = 336
        self.performMenuMutationWithoutAnimation {
            defer { self.flushHostedMenuRowRendering(in: menu) }
            self.lastMergedMenuContentSelection = nil
            menu.removeAllItems()
            menu.addItem(self.makeMenuCardItem(
                card,
                id: "codexFocus",
                width: width))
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
            self.addActionableSections(
                [.init(entries: entries)],
                to: menu,
                width: width,
                provider: .codex,
                focusSymbols: true)
        }
    }

    private func addCodexFocusControls(
        to menu: NSMenu,
        width: CGFloat,
        model: UsageMenuCardView.Model?,
        web: OpenAIWebContext,
        exhausted: Bool)
    {
        // Keep a single account's summary visible, even when the full menu uses stacked cards.
        if let display = self.codexAccountMenuDisplay(for: .codex) {
            self.addSwitcher(self.makeCodexAccountSwitcherView(display: display, menu: menu, width: width), to: menu)
        }
        if web.canShowBuyCredits, exhausted || (model?.creditsRemaining ?? 0) > 0 {
            menu.addItem(self.makeBuyCreditsItem())
        }
        self.addStorageMenuCardSection(to: menu, provider: .codex, width: width)
        let start = menu.numberOfItems
        if !self.store.planUtilizationHistorySelection(for: .codex).histories.isEmpty {
            self.addUsageHistoryMenuItemIfNeeded(to: menu, provider: .codex, width: width)
        }
        self.addOpenAIWebItemsIfNeeded(
            to: menu,
            currentProvider: .codex,
            context: web,
            addedOpenAIWebItems: false,
            appendSeparator: false)
        for item in menu.items.dropFirst(start) where item.hasSubmenu {
            let plan = item.representedObject as? String == "usageHistorySubmenu"
            item.image = NSImage(
                systemSymbolName: plan ? "gauge.with.dots.needle.50percent" : "chart.xyaxis.line",
                accessibilityDescription: nil)
        }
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
