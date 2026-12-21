import CodexBarCore
import Foundation
import SwiftUI
import Testing
@testable import CodexBar

struct StorageBreakdownSegmentTests {
    @Test @MainActor
    func `folds overflow into eighth segment without losing paths`() {
        let components = (1...10).map { index in
            ProviderStorageFootprint.Component(path: "/tmp/item-\(index)", totalBytes: Int64(index))
        }
        let view = StorageBreakdownMenuView(
            footprint: Self.footprint(components: components),
            width: 310)

        #expect(view._segmentNamesForTesting == [
            "item-1", "item-2", "item-3", "item-4", "item-5", "item-6", "item-7", "Other (3 items)",
        ])
        #expect(view._segmentBytesForTesting == [1, 2, 3, 4, 5, 6, 7, 27])
        #expect(view._overflowNamesForTesting == ["item-8", "item-9", "item-10"])
        #expect(view.copyablePaths == components.map(\.path))
    }

    @Test @MainActor
    func `dial uses actual byte shares including tiny and empty paths`() {
        let ranges = MenuDistributionDial<EmptyView>.ranges([1_000_000, 1, 0])
        #expect(ranges.count == 3)
        #expect(ranges[0].upperBound > 0.99999)
        #expect(!ranges[1].isEmpty)
        #expect(ranges[1].upperBound == 1)
        #expect(ranges[2].isEmpty)
        let empty = MenuDistributionDial<EmptyView>.ranges([0, -1, .nan])
        #expect(empty == [0..<0, 0..<0, 0..<0])
        let extreme = MenuDistributionDial<EmptyView>.ranges([Double(Int64.max), Double(Int64.max)])
        #expect(extreme == [0..<0.5, 0.5..<1])
    }

    @Test @MainActor
    func `negative component sizes clamp to zero`() {
        let components = [
            ProviderStorageFootprint.Component(path: "/tmp/negative", totalBytes: -10),
            ProviderStorageFootprint.Component(path: "/tmp/positive", totalBytes: 10),
        ]
        let view = StorageBreakdownMenuView(footprint: Self.footprint(components: components), width: 310)
        #expect(view._segmentBytesForTesting == [0, 10])
    }

    private static func footprint(
        components: [ProviderStorageFootprint.Component]) -> ProviderStorageFootprint
    {
        ProviderStorageFootprint(
            provider: .claude,
            totalBytes: components.reduce(Int64(0)) { partial, component in
                let (sum, overflowed) = partial.addingReportingOverflow(max(component.totalBytes, 0))
                return overflowed ? .max : sum
            },
            paths: components.map(\.path),
            missingPaths: [],
            unreadablePaths: [],
            components: components,
            updatedAt: Date(timeIntervalSince1970: 0))
    }
}
