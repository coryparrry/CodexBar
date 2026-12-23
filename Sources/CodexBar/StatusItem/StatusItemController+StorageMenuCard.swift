import AppKit
import CodexBarCore
import SwiftUI

struct StorageMenuRow: View {
    let footprint: ProviderStorageFootprint
    let width: CGFloat
    @Environment(\.menuItemHighlighted) private var highlighted

    var body: some View {
        let segments = StorageBreakdownMenuView.segments(for: self.footprint)
        HStack(spacing: 10) {
            MenuDistributionDial(slices: segments.map {
                .init(value: Double($0.bytes), color: $0.color)
            }, diameter: 34) {
                Image(systemName: "internaldrive").font(.caption.weight(.semibold))
            }
            Text(L("Storage")).font(.headline)
            Spacer(minLength: 4)
            Text(UsageFormatter.byteCountString(self.footprint.totalBytes)).font(.menuValue)
                .lineLimit(1).minimumScaleFactor(0.75)
        }
        .foregroundStyle(MenuHighlightStyle.primary(self.highlighted))
        .padding(.leading, UsageMenuCardLayout.horizontalPadding)
        .padding(.trailing, 32)
        .padding(.vertical, 3)
        .frame(width: self.width, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

extension StatusItemController {
    @discardableResult
    func addStorageMenuCardSection(to menu: NSMenu, provider: UsageProvider, width: CGFloat) -> Bool {
        guard let storageText = self.store.storageFootprintText(for: provider) else { return false }
        let storageSubmenu = self.makeStorageBreakdownSubmenu(provider: provider, width: width)
        if let storageSubmenu, self.menuCardRenderingEnabledForController,
           let footprint = self.store.storageFootprint(for: provider), footprint.hasLocalData
        {
            let item = self.makeMenuCardItem(
                StorageMenuRow(footprint: footprint, width: width),
                id: "menuCardStorage",
                width: width,
                heightCacheScope: provider.rawValue,
                heightCacheFingerprint: "storageDial",
                submenu: storageSubmenu,
                submenuIndicatorAlignment: .trailing,
                submenuIndicatorTopPadding: 0)
            item.title = L("Storage") + "  " + storageText
            menu.addItem(item)
        } else {
            menu.addItem(Self.makeNativeStorageMenuCardItem(storageText: storageText, submenu: storageSubmenu))
        }
        return true
    }

    private static func makeNativeStorageMenuCardItem(storageText: String, submenu: NSMenu?) -> NSMenuItem {
        let menuFont = NSFont.menuFont(ofSize: 0)
        let title = NSMutableAttributedString(string: L("Storage"), attributes: [.font: menuFont])
        title.append(NSAttributedString(
            string: "  \(storageText)",
            attributes: [.font: menuFont, .foregroundColor: NSColor.secondaryLabelColor]))
        let item = NSMenuItem(title: L("Storage"), action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "internaldrive", accessibilityDescription: nil)
        item.attributedTitle = title
        item.isEnabled = submenu != nil
        item.representedObject = "menuCardStorage"
        item.submenu = submenu
        return item
    }
}
