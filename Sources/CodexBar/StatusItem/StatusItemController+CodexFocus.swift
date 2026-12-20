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
        let card = CodexFocusCard(
            usage: usage,
            status: status,
            isError: model?.subtitleStyle == .error,
            recent: recent,
            resetStyle: self.settings.resetTimeDisplayStyle,
            now: now)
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
            let meta = MenuDescriptor.metaSection(
                updateReady: self.updater.updateStatus.isUpdateReady,
                availableUpdateVersion: self.updater.updateStatus.availableVersion,
                isInstallingUpdate: self.updater.updateStatus.isInstalling)
            let entries = meta.entries.filter {
                if case .action(_, .about) = $0 { return false }
                return true
            }
            self.addActionableSections([.init(entries: entries)], to: menu, width: width, provider: .codex)
        }
    }
}
