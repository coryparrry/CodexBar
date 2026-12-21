import AppKit
import CodexBarCore
import SwiftUI
import Testing
@testable import CodexBar

@MainActor
struct CodexFocusTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func window(_ used: Double, minutes: Int = 300, reset: Double = 4800) -> RateWindow {
        RateWindow(
            usedPercent: used,
            windowMinutes: minutes,
            resetsAt: self.now.addingTimeInterval(reset),
            resetDescription: nil)
    }

    private func snapshot(_ first: RateWindow, _ second: RateWindow? = nil, age: Double = 0) -> UsageSnapshot {
        UsageSnapshot(
            primary: first,
            secondary: second,
            tertiary: nil,
            updatedAt: self.now.addingTimeInterval(-age))
    }

    @Test
    func `the title shows only remaining session percentage unless weekly blocks it`() {
        let session = self.window(28)
        let weekly = self.window(62, minutes: 10080)
        let usage = CodexFocusUsage(snapshot: self.snapshot(weekly, session), now: self.now)
        #expect(usage.title == "72%")
        #expect(usage.lanes.count == 2)
        let blocked = self.snapshot(session, self.window(100, minutes: 10080))
        #expect(CodexFocusUsage(snapshot: blocked, now: self.now).title == "0%")
        #expect(CodexFocusUsage(snapshot: nil, now: self.now).title == "—")
        #expect(CodexFocusUsage(snapshot: self.snapshot(weekly), now: self.now).title == "38%")
    }

    @Test
    func `monthly allowance is a fallback and expired quotas drop out on reopen`() {
        let monthly = self.window(35, minutes: 43200)
        let snapshot = self.snapshot(self.window(15, reset: 10))
        let before = CodexFocusUsage(snapshot: snapshot, now: self.now, monthly: monthly)
        let after = CodexFocusUsage(snapshot: snapshot, now: self.now.addingTimeInterval(11), monthly: monthly)
        #expect(before.title == "85%")
        #expect(after.title == "65%")
        #expect(after.lanes.first?.window == monthly)
    }

    @Test
    func `unused weekly rings disappear but the main provider stays after reset`() {
        let fresh = self.snapshot(self.window(0), self.window(0, minutes: 10080))
        let usage = CodexFocusUsage(snapshot: fresh, now: self.now)
        #expect(usage.title == "100%")
        #expect(usage.lanes.count == 1)
    }

    @Test
    func `background refreshes and expired windows cannot keep idle providers visible`() {
        let weekly = self.window(12, minutes: 10080)
        for snapshot in [
            self.snapshot(self.window(0)),
            self.snapshot(self.window(70, reset: -1)),
            self.snapshot(self.window(50, minutes: 43200)),
            self.snapshot(self.window(.nan)),
            self.snapshot(weekly, age: 604_800),
        ] {
            #expect(CodexFocusUsage.recentWindow(snapshot, now: self.now) == nil)
        }
        #expect(CodexFocusUsage.recentWindow(self.snapshot(self.window(0), weekly), now: self.now) == weekly)
    }

    @Test
    func `focus shows dashboard and relevant actions without duplicating app commands`() {
        let descriptor = MenuDescriptor(sections: [
            .init(entries: [
                .action("Account", .addCodexAccount),
                .action("Dashboard", .dashboard),
                .action("Status", .statusPage),
                .action("Changelog", .changelog),
            ]),
            .init(entries: [.action("Refresh", .refresh), .action("Quit", .quit)]),
        ])
        func actions(account: Bool, incident: Bool) -> [MenuDescriptor.MenuAction] {
            descriptor.codexFocusActions(needsAccount: account, hasIncident: incident)
                .flatMap(\.entries).compactMap { entry in
                    guard case let .action(_, action) = entry else { return nil }
                    return action
                }
        }
        #expect(actions(account: false, incident: false) == [.dashboard])
        #expect(actions(account: true, incident: false) == [.addCodexAccount, .dashboard])
        #expect(actions(account: false, incident: true) == [.dashboard, .statusPage])
    }

    @Test
    func `spending zooms to recent days without losing older or missing data`() {
        let points = (0..<30).map { day in
            InlineUsageDashboardModel.Point(
                id: String(day),
                label: "",
                value: day == 3 ? 2 : nil,
                accessibilityValue: "")
        }
        #expect(CodexSpendTrend.visibleDays(points) == points)
        let recent = points + [.init(id: "30", label: "", value: 7, accessibilityValue: "")]
        #expect(CodexSpendTrend.visibleDays(recent) == Array(recent.suffix(7)))
        #expect(CodexSpendTrend.visibleDays([]).isEmpty)
        let active = points[3]
        let gap = points[4]
        #expect(CodexSpendTrend.plotDays([gap, active, gap, active, gap]) == [active, gap, active, gap])
        let zero = CodexSpendTrend.Point(id: "zero", label: "", value: 0, accessibilityValue: "")
        #expect(CodexSpendTrend.plotDays([gap, zero, active]) == [zero, active])
        #expect(CodexSpendTrend.plotDays([gap]).isEmpty)
        #expect(CodexSpendTrend.plotDays([gap, active]) == [active])
        #expect(CodexSpendTrend.runIDs([active, active, points[4], active]) == [0, 0, 1, 1])
    }

    @Test
    func `settings retains scales for annotated quotas and renders both rows at narrow widths`() throws {
        let session = self.details(weekly: false).metrics[0]
        var weekly = self.details(weekly: true).metrics[0]
        weekly.title = "Weekly"
        weekly.percent = 38
        weekly.resetText = "Resets in 3d 20h"
        func summary(_ metrics: [ProviderQuotaSummary.Metric]) -> ProviderQuotaSummary {
            ProviderQuotaSummary(provider: .codex, metrics: metrics, tint: .teal, hasCustomAccent: false)
        }
        #expect(summary([session]).supportsDial)
        let custom = ProviderQuotaSummary(provider: .codex, metrics: [session], tint: .orange, hasCustomAccent: true)
        #expect(!custom.supportsDial)
        #expect(!summary([]).supportsDial)
        #expect(!summary([session, weekly, session]).supportsDial)
        #expect(!summary([.status(id: "status", title: "Usage", text: "Pending", percentStyle: .used)]).supportsDial)
        var annotated = session
        annotated.pacePercent = 30
        #expect(!summary([annotated, weekly]).supportsDial)
        let preview = summary([session, weekly])
        #expect(preview.supportsDial)
        for scheme in [ColorScheme.light, .dark] {
            for width in [280, 480] {
                let renderer = ImageRenderer(content: preview.padding(16).frame(width: CGFloat(width))
                    .background(scheme == .light ? Color(white: 0.96) : Color(white: 0.16))
                    .environment(\.colorScheme, scheme))
                renderer.scale = 2
                let image = try #require(renderer.cgImage)
                #expect(image.width == width * 2)
                #expect(image.height > 230)
                if let path = ProcessInfo.processInfo.environment["CODEXBAR_FOCUS_RENDER"] {
                    let png = try #require(NSBitmapImageRep(cgImage: image).representation(
                        using: .png,
                        properties: [:]))
                    try png.write(to: URL(fileURLWithPath: "\(path)-settings-\(width)-\(scheme).png"))
                }
            }
        }
    }

    private func details(weekly: Bool, costs: Bool = true, onPace: Bool = false) -> UsageMenuCardView.Model {
        let values: [Double] = [
            2,
            4,
            3,
            7,
            2,
            3,
            6,
            5,
            3,
            8,
            5,
            7,
            10,
            4,
            6,
            3,
            5,
            8,
            4,
            2,
            5,
            3,
            4,
            9,
            15,
            26,
            12,
            32,
            8,
            14.46,
        ]
        let dashboard = InlineUsageDashboardModel(
            accessibilityLabel: "Codex usage",
            valueStyle: .currencyUSD,
            kpis: [
                .init(title: "Today", value: "$7.00", emphasis: true),
                .init(title: "Last 30 days", value: "$150.00", emphasis: false),
                .init(title: "Latest tokens", value: "1.24M", emphasis: false),
                .init(title: "30-day tokens", value: "18.4M", emphasis: false),
            ],
            points: values.enumerated().map { day, value in
                .init(
                    id: String(day),
                    label: String(day + 1),
                    value: weekly && day < 24 ? nil : value,
                    accessibilityValue: String(value))
            },
            detailLines: [L("Partial local history · recorded token subtotal"), L("codex_api_estimate_hint")],
            codexCostRows: [
                .init(period: "Today", cost: "$14.46", tokens: "25M"),
                .init(period: "Est. Window", cost: "≥ $14.46", tokens: "≥ 25M"),
                .init(period: "Last 30 days", cost: "$856.80", tokens: "1.6B"),
            ],
            quotaWindows: weekly ? [] : [
                .init(id: "current", title: "Current window", range: "Dec 16 – Dec 23", value: "$28 · 3.6M"),
                .init(id: "previous", title: "Previous window", range: "Dec 9 – Dec 16", value: "$37 · 4.2M"),
            ],
            barColor: .teal,
            currencyCode: "USD",
            chartTitle: "Daily spend · 30 days")
        let metric = UsageMenuCardView.Model.Metric(
            id: weekly ? "secondary" : "primary",
            title: "Session",
            percent: 74,
            percentStyle: .left,
            resetText: nil,
            detailText: nil,
            detailLeftText: weekly && !onPace ? "2% in deficit · Runs out in 3d 20h" : "Lasts until reset",
            detailRightText: nil,
            pacePercent: nil,
            paceOnTop: true)
        return UsageMenuCardView.Model(
            provider: .codex,
            providerName: "Codex",
            email: "alex@example.com",
            subtitleText: "Updated just now",
            subtitleStyle: .info,
            planText: "Pro Lite",
            metrics: [metric],
            usageNotes: [],
            openAIAPIUsage: nil,
            inlineUsageDashboard: costs ? dashboard : nil,
            creditsText: weekly ? "0 left" : "320 remaining",
            creditsRemaining: weekly ? 0 : 320,
            creditsProgressPercent: nil,
            creditsScaleText: nil,
            creditsHintText: nil,
            creditsHintCopyText: nil,
            providerCost: nil,
            tokenUsage: nil,
            placeholder: nil,
            progressColor: .teal)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `the allowance leaves the native menu visible around the dial and legend`(scheme: ColorScheme) throws {
        let snapshot = self.snapshot(self.window(43, minutes: 10080))
        let card = CodexFocusCard(
            usage: CodexFocusUsage(snapshot: snapshot, now: self.now),
            status: "Updated just now",
            isError: false,
            recent: [],
            resetStyle: .countdown,
            now: self.now)
        let renderer = ImageRenderer(content: card.frame(width: 336).environment(\.colorScheme, scheme))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let bitmap = NSBitmapImageRep(cgImage: image)
        // Sample the whitespace throughout the card so small layout and font changes are harmless.
        var transparent = 0
        var samples = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 4) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 4) {
                samples += 1
                if let pixel = bitmap.colorAt(x: x, y: y), pixel.alphaComponent < 0.05 {
                    transparent += 1
                }
            }
        }
        #expect(transparent > samples * 3 / 4)
    }

    @Test
    func `popup keeps annotated scales and renders recent providers with history`() throws {
        let metric = self.details(weekly: false).metrics[0]
        var marked = metric
        marked.pacePercent = 35
        func row(_ live: UsageMenuCardView.Model.Metric, layout: UsageMenuCardView.Model.Metric) -> MetricRow {
            MetricRow(metric: live, layoutMetric: layout, title: live.title, progressColor: .teal)
        }
        #expect(row(metric, layout: metric).usesRing)
        #expect(!row(marked, layout: metric).usesRing)
        #expect(!row(metric, layout: marked).usesRing)
        let now = try #require(DailyBarChartDetailLines.dateFromDayKey("2026-12-21"))
        let days = (1...21).map { day in
            OpenAIDashboardDailyBreakdown(
                day: String(format: "2026-12-%02d", day), services: [], totalCreditsUsed: Double(day % 8 + 1))
        }
        let card = CodexFocusCard(
            usage: CodexFocusUsage(snapshot: self.snapshot(self.window(26)), now: self.now),
            status: "Updated just now",
            isError: false,
            recent: [.init(id: .claude, window: self.window(40))],
            resetStyle: .countdown,
            now: self.now,
            details: self.details(weekly: false))
        for scheme in [ColorScheme.light, .dark] {
            let content = VStack(alignment: .leading, spacing: 0) {
                card
                CodexFocusWebSummary(title: "Credits history", days: days, now: now)
            }
            let renderer = ImageRenderer(content: content.frame(width: 336)
                .background(scheme == .light ? Color(white: 0.96) : Color(white: 0.16))
                .environment(\.colorScheme, scheme))
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            #expect(image.width == 672)
            #expect(image.height > 800)
            // The chart contains an AppKit hover overlay. Render it with its native host.
            let host = NSHostingView(rootView: CreditsHistoryChartMenuView(breakdown: days, width: 336)
                .frame(width: 336)
                .background(scheme == .light ? Color(white: 0.96) : Color(white: 0.16))
                .environment(\.colorScheme, scheme))
            host.appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
            host.frame = CGRect(origin: .zero, size: host.fittingSize)
            host.layoutSubtreeIfNeeded()
            #expect(host.bounds.width == 336)
            #expect(host.bounds.height > 160)
            if let path = ProcessInfo.processInfo.environment["CODEXBAR_FOCUS_RENDER"] {
                let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                try png.write(to: URL(fileURLWithPath: "\(path)-popup-\(scheme).png"))
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let chart = try #require(bitmap.representation(using: .png, properties: [:]))
                try chart.write(to: URL(fileURLWithPath: "\(path)-history-\(scheme).png"))
            }
        }
    }

    @Test(arguments: ["summary", "details", "weekly"])
    func `render the focus card in both appearances`(variant: String) throws {
        let weekly = variant == "weekly"
        let expanded = variant != "summary"
        let snapshot = weekly ? self.snapshot(self.window(6, minutes: 10080, reset: 583_200)) :
            self.snapshot(self.window(26), self.window(58, minutes: 10080, reset: 240_000))
        let card = CodexFocusCard(
            usage: CodexFocusUsage(snapshot: snapshot, now: self.now),
            status: "Updated just now",
            isError: false,
            recent: [],
            resetStyle: .countdown,
            now: self.now,
            details: expanded ? self.details(weekly: weekly) : nil,
            costsSpanAccounts: expanded)
        for scheme in [ColorScheme.light, .dark] {
            let renderer = ImageRenderer(content: card.frame(width: 336)
                .background(scheme == .light ? Color(white: 0.96) : Color(white: 0.16))
                .environment(\.colorScheme, scheme))
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            #expect(image.width == 672)
            // ImageRenderer paints unsupported AppKit overlays as a solid yellow warning.
            let bitmap = NSBitmapImageRep(cgImage: image)
            let warningPixels = stride(from: 0, to: image.height, by: 12).filter { y in
                guard let pixel = bitmap.colorAt(x: 86, y: y)?.usingColorSpace(.sRGB) else { return false }
                return pixel.redComponent > 0.9 && pixel.greenComponent > 0.7 && pixel.blueComponent < 0.45
            }
            #expect(warningPixels.isEmpty)
            if weekly {
                #expect((650...820).contains(image.height))
            } else if expanded {
                #expect((780...1080).contains(image.height))
            } else {
                #expect(image.height < 490)
            }
            if let path = ProcessInfo.processInfo.environment["CODEXBAR_FOCUS_RENDER"] {
                let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                try png.write(to: URL(fileURLWithPath: "\(path)-\(variant)-\(scheme).png"))
            }
        }
    }

    @Test(arguments: [0, 3, 14])
    func `focus keeps the plan curve without growing a second usage section for older windows`(pastWeeks: Int) throws {
        let reset = self.now.addingTimeInterval(2 * 86400)
        var entries: [PlanUtilizationHistoryEntry] = []
        for week in (0..<pastWeeks).reversed() {
            let end = reset.addingTimeInterval(-604_800 * Double(week + 1))
            entries.append(.init(
                capturedAt: end.addingTimeInterval(-3600),
                usedPercent: Double(35 + week * 17 % 65),
                resetsAt: end))
        }
        for (day, used) in [3.0, 16, 22, 47, 51, 64].enumerated() {
            entries.append(.init(
                capturedAt: self.now.addingTimeInterval(Double(day - 5) * 86400),
                usedPercent: used,
                resetsAt: reset))
        }
        let history = PlanUtilizationSeriesHistory(name: .weekly, windowMinutes: 10080, entries: entries)
        let snapshot = self.snapshot(self.window(64, minutes: 10080, reset: 172_800))
        let plan = QuotaBurndownChartMenuView(
            provider: .codex,
            histories: [history],
            snapshot: snapshot,
            width: 0,
            referenceDate: self.now,
            focus: true)
        #expect(plan.hasSeries)
        #expect(plan._seriesRemainingForTesting["weekly:10080"] == 36)
        let card = CodexFocusCard(
            usage: CodexFocusUsage(snapshot: snapshot, now: self.now),
            status: "Updated just now",
            isError: false,
            recent: [],
            resetStyle: .countdown,
            now: self.now,
            details: self.details(weekly: true, costs: pastWeeks != 0, onPace: true),
            plan: plan,
            waitingForCosts: pastWeeks == 0,
            scanningCosts: pastWeeks == 0,
            costsSpanAccounts: true)
        for scheme in [ColorScheme.light, .dark] {
            let renderer = ImageRenderer(content: card.frame(width: 336)
                .background(scheme == .light ? Color(white: 0.96) : Color(white: 0.16))
                .environment(\.colorScheme, scheme))
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            #expect(image.width == 672)
            let expected = pastWeeks == 0 ? 540...700 : 850...970
            #expect(expected.contains(image.height))
            if let path = ProcessInfo.processInfo.environment["CODEXBAR_FOCUS_RENDER"] {
                let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                try png.write(to: URL(fileURLWithPath: "\(path)-plan-\(pastWeeks)-\(scheme).png"))
            }
        }
    }
}
