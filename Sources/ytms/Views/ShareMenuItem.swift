import AppKit
import SwiftUI

/// A standard "Share…" menu item backed by `NSSharingServicePicker`. SwiftUI's `ShareLink` adds
/// extra bottom padding when it sits at the end of a macOS context menu; a plain `Button` keeps
/// the menu's bottom margin symmetric with its top.
struct ShareMenuItem: View {
    let item: URL

    var body: some View {
        Button("Share…", systemImage: "square.and.arrow.up", action: share)
    }

    private func share() {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow,
              let view = window.contentView else { return }
        let windowPoint = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        var point = view.convert(windowPoint, from: nil)
        if !view.bounds.contains(point) {
            point = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
        }
        let rect = NSRect(x: point.x, y: point.y, width: 1, height: 1)
        NSSharingServicePicker(items: [item]).show(relativeTo: rect, of: view, preferredEdge: .minY)
    }
}
