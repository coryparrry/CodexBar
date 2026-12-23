import SwiftUI

enum UsageMenuCardLayout {
    static let horizontalPadding: CGFloat = 16
    static let headerOnlyVerticalPadding: CGFloat = 6
    static let headerContentSpacing: CGFloat = 10
    static let sectionTopPadding: CGFloat = 6
    static let usageSectionTopPadding: CGFloat = 10
    static let sectionBottomPadding: CGFloat = 6
    static let headerLineSpacing: CGFloat = 4
    static let headerColumnSpacing: CGFloat = 6

    static var postHeaderDividerContentSpacing: CGFloat {
        // Reproduces Overview's header-bottom + usage-top gap so full cards align.
        sectionBottomPadding + usageSectionTopPadding
    }
}

extension Font {
    static let menuValue = Font.system(.body, design: .rounded, weight: .semibold).monospacedDigit()
}

/// Small counterpart of the main dial for rows where the percentage is already spelled out.
struct MenuQuotaRing: View {
    let percent: Double
    let tint: Color
    @Environment(\.menuItemHighlighted) private var highlighted

    var body: some View {
        let fraction = self.percent.isFinite ? min(100, max(0, self.percent)) / 100 : 0
        let color = MenuHighlightStyle.progressTint(self.highlighted, fallback: self.tint)
        ZStack {
            Circle().stroke(MenuHighlightStyle.progressTrack(self.highlighted), lineWidth: 3)
            if fraction > 0 {
                Circle().trim(from: 0, to: fraction)
                    .stroke(
                        AngularGradient(colors: [color.opacity(0.65), color], center: .center),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .padding(1.5)
        .accessibilityHidden(true)
    }
}

struct MenuDetailHeading: View {
    let title: String
    let symbol: String

    var body: some View {
        Label(self.title, systemImage: self.symbol)
            .font(.usageHeading)
            .accessibilityAddTraits(.isHeader)
    }
}
