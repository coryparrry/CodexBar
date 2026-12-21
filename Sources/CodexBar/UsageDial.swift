import SwiftUI

extension Font {
    static let usageHeading = Font.system(size: 17, weight: .semibold)
    static let usageTotal = Font.system(.title2, design: .rounded, weight: .semibold).monospacedDigit()
}

extension View {
    func usageBadge(emphasized: Bool = false) -> some View {
        self.font(.caption.weight(emphasized ? .bold : .semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(.quaternary, in: Capsule())
    }
}

struct UsageDial<Center: View>: View {
    struct Ring {
        let percent: Double
        let color: Color
    }

    let rings: [Ring]
    @ViewBuilder let center: Center
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let single = self.rings.count == 1
        ZStack {
            UsageDialTicks()
            ForEach(self.rings.indices, id: \.self) { index in
                self.arc(self.rings[index], single: single)
                    .padding(CGFloat(index) * 11 + 11)
            }
            self.center
        }
        .frame(width: 98, height: 98)
        .accessibilityHidden(true)
    }

    private func arc(_ lane: Ring, single: Bool) -> some View {
        let stroke = StrokeStyle(lineWidth: single ? 8 : 7, lineCap: .round)
        let end = self.scheme == .dark ? Color.mint : Color.teal
        let colors = single ? [Color.indigo, .blue, .cyan, end] : [
            lane.color.opacity(0.65),
            lane.color,
        ]
        let fraction = lane.percent / 100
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

struct UsageDialTicks: View {
    var body: some View {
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
    }
}
