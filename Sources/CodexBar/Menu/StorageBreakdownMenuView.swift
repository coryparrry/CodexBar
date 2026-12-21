import AppKit
import CodexBarCore
import SwiftUI

struct StorageBreakdownMenuView: View {
    let footprint: ProviderStorageFootprint
    let width: CGFloat
    let maxHeight: CGFloat
    let onHeightChange: ((CGFloat) -> Void)?

    @State private var otherExpanded = false
    @State private var showsCleanup = false
    @State private var hoveredID: String?

    init(
        footprint: ProviderStorageFootprint,
        width: CGFloat,
        maxHeight: CGFloat = 560,
        onHeightChange: ((CGFloat) -> Void)? = nil)
    {
        self.footprint = footprint
        self.width = width
        self.maxHeight = maxHeight
        self.onHeightChange = onHeightChange
    }

    /// One entry in the storage dial and its matching legend row. Overflow components past the row
    /// budget collapse into a single trailing "Other" segment with no copyable path of its own.
    struct Segment: Identifiable {
        let id: String
        let name: String
        let bytes: Int64
        let color: Color
        let path: String?
    }

    /// How many legend rows we let the breakdown show before collapsing the tail into "Other".
    private static let maxRows = 8

    var cleanupRecommendations: [ProviderStorageRecommendation] {
        self.footprint.cleanupRecommendations
    }

    var copyablePaths: [String] {
        let recommendationPaths = self.cleanupRecommendations.map(\.path)
        return self.footprint.components.map(\.path) + recommendationPaths
    }

    /// Visible components mapped to colored segments, with any tail beyond `maxRows` folded into a
    /// single "Other" entry so the dial and legend never exceed the row budget.
    private var segments: [Segment] {
        Self.segments(for: self.footprint)
    }

    static func segments(for footprint: ProviderStorageFootprint) -> [Segment] {
        let components = footprint.components
        let overflow = Self.overflow(in: footprint)
        let visible = components.dropLast(overflow.count)
        let segments = visible.enumerated().map { index, component in
            Segment(
                id: component.id,
                name: component.name,
                bytes: max(component.totalBytes, 0),
                color: MenuDistributionPalette.color(index),
                path: component.path)
        }
        guard !overflow.isEmpty else { return segments }

        let otherBytes = overflow.reduce(Int64(0)) { partial, component in
            let bytes = max(component.totalBytes, 0)
            let (sum, overflowed) = partial.addingReportingOverflow(bytes)
            return overflowed ? .max : sum
        }
        return segments + [
            Segment(
                id: "__other__",
                name: String(format: L("Other (%d items)"), overflow.count),
                bytes: otherBytes,
                color: .secondary,
                path: nil),
        ]
    }

    /// The components folded into the trailing "Other" segment, revealed when it is expanded.
    private var overflowComponents: ArraySlice<ProviderStorageFootprint.Component> {
        Self.overflow(in: self.footprint)
    }

    private static func overflow(in footprint: ProviderStorageFootprint)
    -> ArraySlice<ProviderStorageFootprint.Component> {
        let components = footprint.components
        guard components.count > Self.maxRows else { return [] }
        return components.dropFirst(Self.maxRows - 1)
    }

    var body: some View {
        ScrollView(.vertical) {
            self.content
                .onGeometryChange(for: CGFloat.self) { proxy in
                    ceil(proxy.size.height)
                } action: { height in
                    self.onHeightChange?(min(height, self.maxHeight))
                }
        }
        .scrollIndicators(.visible)
        .frame(
            minWidth: self.width,
            idealWidth: self.width,
            maxWidth: self.width,
            maxHeight: self.maxHeight,
            alignment: .topLeading)
    }

    private var content: some View {
        let segments = self.segments
        let recommendations = self.cleanupRecommendations
        let total = segments.reduce(0.0) { $0 + Double($1.bytes) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                MenuDetailHeading(title: L("Storage"), symbol: "internaldrive")
                Spacer()
                Text(ProviderDescriptorRegistry.descriptor(for: self.footprint.provider).metadata.displayName)
                    .lineLimit(1).usageBadge()
            }
            if segments.isEmpty {
                Text(L("No local data found")).font(.subheadline).foregroundStyle(.secondary)
            } else {
                self.summary(segments, total: total)
                Divider()
                ForEach(segments) { segment in
                    self.legendRow(segment, total: total)
                }
            }
            if !recommendations.isEmpty {
                Divider()
                Button {
                    self.showsCleanup.toggle()
                } label: {
                    HStack(spacing: 7) {
                        Label(L("Cleanup ideas"), systemImage: "sparkles")
                            .font(.headline)
                        Spacer()
                        Text(recommendations.count, format: .number).usageBadge()
                        Image(systemName: self.showsCleanup ? "chevron.down" : "chevron.right")
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(self.showsCleanup ? L("Collapse") : L("Expand"))
                if self.showsCleanup {
                    ForEach(recommendations) { recommendation in
                        self.recommendationRow(recommendation)
                    }
                }
            }
            if !self.footprint.unreadablePaths.isEmpty {
                Text(String(format: L("%d unreadable item(s) skipped"), self.footprint.unreadablePaths.count))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(width: self.width, alignment: .leading)
        .codexBarLocalized()
    }

    private func summary(_ segments: [Segment], total: Double) -> some View {
        let selection = segments.firstIndex { $0.id == self.hoveredID }
        let selected = selection.map { segments[$0] }
        let amount = selected?.bytes ?? self.footprint.totalBytes
        return HStack(spacing: 14) {
            MenuDistributionDial(
                slices: segments.map { .init(value: Double($0.bytes), color: $0.color) },
                selection: selection)
            {
                if let selected, total > 0 {
                    Text(Self.share(selected.bytes, total: total)).font(.menuValue)
                } else if let icon = ProviderBrandIcon.image(for: self.footprint.provider) {
                    Image(nsImage: icon).resizable().scaledToFit().frame(width: 24, height: 24)
                } else {
                    Image(systemName: "internaldrive").font(.title2)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(selected?.name ?? L("This Mac")).font(.headline)
                    .lineLimit(1).truncationMode(.middle)
                Text(UsageFormatter.byteCountString(amount))
                    .font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.65)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private static func share(_ bytes: Int64, total: Double) -> String {
        guard total > 0 else { return "—" }
        return (Double(bytes) / total).formatted(.percent.precision(.fractionLength(0...1)))
    }

    private func byteCount(_ bytes: Int64) -> some View {
        Text(UsageFormatter.byteCountString(bytes))
            .font(.system(.subheadline, design: .rounded, weight: .semibold).monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    private func legendRow(_ segment: Segment, total: Double) -> some View {
        let isOther = segment.path == nil
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle()
                    .fill(segment.color)
                    .frame(width: 9, height: 9)
                Text(segment.name)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(segment.path ?? segment.name)
                Spacer(minLength: 0)
                Text(Self.share(segment.bytes, total: total))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
                Text(UsageFormatter.byteCountString(segment.bytes)).font(.menuValue)
                    .fixedSize().frame(minWidth: 64, alignment: .trailing)
                if let path = segment.path {
                    StoragePathCopyButton(path: path)
                } else {
                    self.otherExpandButton
                }
            }
            .contentShape(Rectangle())
            .onHover { inside in
                if inside {
                    self.hoveredID = segment.id
                } else if self.hoveredID == segment.id {
                    self.hoveredID = nil
                }
            }
            if isOther, self.otherExpanded {
                self.overflowList
            }
        }
    }

    private var otherExpandButton: some View {
        Button {
            self.otherExpanded.toggle()
        } label: {
            Image(systemName: self.otherExpanded ? "chevron.down" : "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(self.otherExpanded ? L("Collapse") : L("Expand"))
        .accessibilityLabel(self.otherExpanded ? L("Collapse") : L("Expand"))
    }

    /// Plain name + size rows for the items folded into "Other" — no colors, indented under its name.
    private var overflowList: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(self.overflowComponents) { component in
                HStack(spacing: 8) {
                    Text(component.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(component.path)
                    Spacer()
                    StoragePathCopyButton(path: component.path)
                    self.byteCount(component.totalBytes)
                }
            }
        }
        .padding(.leading, 17)
    }

    private func recommendationRow(_ recommendation: ProviderStorageRecommendation) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(L(recommendation.title))
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                self.byteCount(recommendation.bytes)
            }
            HStack(spacing: 4) {
                Text(recommendation.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(recommendation.path)
                    .layoutPriority(1)
                Spacer()
                StoragePathCopyButton(path: recommendation.path)
            }
            Text(L(recommendation.consequence))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

#if DEBUG
extension StorageBreakdownMenuView {
    var _segmentNamesForTesting: [String] {
        self.segments.map(\.name)
    }

    var _segmentBytesForTesting: [Int64] {
        self.segments.map(\.bytes)
    }

    var _overflowNamesForTesting: [String] {
        self.overflowComponents.map(\.name)
    }
}
#endif

struct StoragePathCopyButton: View {
    let path: String

    @State private var didCopy = false
    @State private var resetTask: Task<Void, Never>?

    var body: some View {
        Button {
            self.resetTask?.cancel()
            MenuPasteboardCopy.perform(self.path, completion: {
                self.didCopy = true
                self.resetTask = Task { @MainActor in
                    try? await Task.sleep(for: .seconds(0.9))
                    self.didCopy = false
                }
            })
        } label: {
            Image(systemName: self.didCopy ? "checkmark" : "doc.on.doc")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(self.didCopy ? L("Copied") : L("Copy path"))
        .accessibilityLabel(self.didCopy ? L("Copied") : L("Copy path"))
    }
}
