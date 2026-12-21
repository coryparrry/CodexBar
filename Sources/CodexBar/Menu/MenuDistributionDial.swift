import SwiftUI

/// A partition of a total. Unlike the quota rings, the arcs all share a single scale.
struct MenuDistributionDial<Center: View>: View {
    struct Slice {
        let value: Double
        let color: Color
    }

    let slices: [Slice]
    var diameter: CGFloat = 94
    var selection: Int?
    @ViewBuilder let center: Center
    @Environment(\.menuItemHighlighted) private var highlighted

    static func ranges(_ values: [Double]) -> [Range<Double>] {
        let weights = values.map { $0.isFinite && $0 > 0 ? $0 : 0 }
        let sum = weights.reduce(0, +)
        var edge = 0.0
        return weights.map { weight in
            let start = edge
            if sum > 0 { edge = min(1, edge + weight / sum) }
            return start..<edge
        }
    }

    var body: some View {
        let ranges = Self.ranges(self.slices.map(\.value))
        let small = self.diameter < 56
        let line: CGFloat = small ? 3 : 8
        ZStack {
            if !small { UsageDialTicks() }
            ZStack {
                Circle().stroke(.primary.opacity(0.08), lineWidth: line)
                ForEach(self.slices.indices, id: \.self) { index in
                    let range = ranges[index]
                    let length = range.upperBound - range.lowerBound
                    if length > 0 {
                        let gap = length == 1 ? 0 : min(0.004, length / 6)
                        let color = self.highlighted ? MenuHighlightStyle.selectionText : self.slices[index].color
                        Circle().trim(from: range.lowerBound + gap, to: range.upperBound - gap)
                            .stroke(color.gradient, lineWidth: self.selection == index ? line + 2 : line)
                            .rotationEffect(.degrees(-90))
                            .opacity(self.selection == nil || self.selection == index ? 1 : 0.4)
                    }
                }
            }
            .padding(small ? 2 : 11)
            self.center
        }
        .frame(width: self.diameter, height: self.diameter)
        .accessibilityHidden(true)
    }
}

enum MenuDistributionPalette {
    static let colors: [Color] = [.teal, .indigo, .blue, .mint, .purple, .cyan, .pink, .secondary]

    static func color(_ index: Int) -> Color {
        self.colors[index % self.colors.count]
    }
}
