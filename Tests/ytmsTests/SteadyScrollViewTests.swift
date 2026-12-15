import AppKit
import SwiftUI
import Testing
@testable import ytms

@MainActor struct SteadyScrollViewTests {
    /// A page that fits and one that scrolls are as wide as each other, and take the window's width but for a bar's:
    /// where macOS always shows scroll bars, the first has none and the second has one.
    @Test func contentIsAsWideWithABarAsWithout() async throws {
        let fits = try await contentWidth(height: 100)
        let scrolls = try await contentWidth(height: 2000)
        #expect(fits == scrolls)
        #expect(fits >= 600 - 20)
    }

    /// Made narrower, the page narrows with the window: it isn't held open by the width it had.
    @Test func contentFollowsTheWindow() async throws {
        let narrowed = try await contentWidth(height: 2000, from: 900)
        let widened = try await contentWidth(height: 2000, from: 400)
        #expect(narrowed <= 600)
        #expect(narrowed == widened)
    }

    /// The page's width in a window 600 across, once it was `from`.
    private func contentWidth(height: CGFloat, from: CGFloat = 600) async throws -> CGFloat {
        var width: CGFloat = 0
        let page = SteadyScrollView {
            Color.clear.frame(height: height)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: from, height: 400), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: page)
        host.sizingOptions = []   // the window's size is ours
        window.contentView = host
        for across in [from, 600] {
            window.setContentSize(NSSize(width: across, height: 400))
            for _ in 0..<10 {   // the width is measured, then laid out again
                window.layoutIfNeeded()
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        window.close()
        return width
    }
}
