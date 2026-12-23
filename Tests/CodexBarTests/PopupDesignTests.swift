import AppKit
import CodexBarCore
import SwiftUI
import Testing
@testable import CodexBar

@MainActor
struct PopupDesignTests {
    private let width: CGFloat = 336

    private var footprint: ProviderStorageFootprint {
        let root = "/Users/example/.codex"
        let parts = [("sessions", 3580), ("cache", 1010), ("archived_sessions", 570), ("logs", 160), ("tmp", 38)]
        let components = parts.map { ProviderStorageFootprint.Component(
            path: root + "/" + $0.0, totalBytes: Int64($0.1) * 1_000_000) }
        return ProviderStorageFootprint(
            provider: .codex,
            totalBytes: components.reduce(0) { $0 + $1.totalBytes },
            paths: [root],
            missingPaths: [],
            unreadablePaths: [],
            components: components,
            updatedAt: Date().addingTimeInterval(-120))
    }

    @Test
    func `unattributed days contribute to mixed usage without inventing a totals only breakdown`() {
        let day = OpenAIDashboardDailyBreakdown(day: "2026-12-01", services: [], totalCreditsUsed: 90)
        let detailed = OpenAIDashboardDailyBreakdown(
            day: "2026-12-02", services: [.init(service: "CLI", creditsUsed: 10)], totalCreditsUsed: 10)
        let mixed = UsageBreakdownChartMenuView.includingUnattributedDays([day, detailed])
        #expect(mixed.flatMap(\.services).map(\.creditsUsed) == [90, 10])
        let totals = UsageBreakdownChartMenuView.includingUnattributedDays([day])
        #expect(totals.first?.services.isEmpty == true)
    }

    @Test
    func `storage and history menus fit the popup in both appearances`() throws {
        let days = (1...21).map { day -> OpenAIDashboardDailyBreakdown in
            let local = Double(day * 7 % 11 + 1)
            let cloud = Double(day * 5 % 7)
            return OpenAIDashboardDailyBreakdown(
                day: String(format: "2026-12-%02d", day),
                services: [
                    .init(service: "Local", creditsUsed: local),
                    .init(service: "Cloud", creditsUsed: cloud),
                ],
                totalCreditsUsed: local + cloud)
        }
        let now = try #require(DailyBarChartDetailLines.dateFromDayKey("2026-12-21"))
        let components: [ProviderStatusComponent] = [
            .init(id: "1", name: "API", indicator: .none, status: "operational"),
            .init(id: "2", name: "Sign in", indicator: .minor, status: "degraded_performance"),
            .init(id: "3", name: "Web", indicator: .none, status: "operational"),
            .init(id: "4", name: "File uploads", indicator: .none, status: "operational"),
        ]
        let fixture = try CursorOverviewProofFixture.make()
        try self.render("overview", OverviewSpendSummaryCardView(summary: fixture.summary, days: 30, width: self.width))
        try self.render("storage-row", StorageMenuRow(footprint: self.footprint, width: self.width))
        try self.render("storage", StorageBreakdownMenuView(footprint: self.footprint, width: self.width))
        try self.render("credits", CreditsHistoryChartMenuView(breakdown: days, width: self.width))
        try self.render("usage", UsageBreakdownChartMenuView(breakdown: days, now: now, width: self.width))
        try self.render("status", StatusComponentsMenuView(components: components, width: self.width))
        let daily = days.map { CostUsageDailyReport.Entry(
            date: $0.day,
            inputTokens: nil,
            outputTokens: nil,
            totalTokens: Int($0.totalCreditsUsed * 5000),
            costUSD: $0.totalCreditsUsed,
            modelsUsed: nil,
            modelBreakdowns: nil) }
        try self.render("cost", CostHistoryChartMenuView(
            provider: .codex,
            daily: daily,
            totalCostUSD: days.reduce(0) { $0 + $1.totalCreditsUsed },
            hidePersonalInfo: true,
            width: self.width))
    }

    private func render(_ name: String, _ content: some View) throws {
        for scheme in [ColorScheme.light, .dark] {
            let host = NSHostingView(rootView: content.frame(width: self.width)
                .background(scheme == .light ? Color(white: 0.96) : Color(white: 0.16))
                .environment(\.colorScheme, scheme))
            host.appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
            let size = host.fittingSize
            #expect(size.width == self.width)
            #expect(size.height > 24 && size.height <= 560)
            guard let folder = ProcessInfo.processInfo.environment["CODEXBAR_POPUP_PROOF"] else { continue }
            host.frame = CGRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: host.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = host.appearance
            window.contentView = host
            defer { window.contentView = nil }
            window.layoutIfNeeded()
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let data = try #require(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name)-\(scheme).png"))
        }
    }
}
