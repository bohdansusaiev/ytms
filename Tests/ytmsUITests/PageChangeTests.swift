import AppKit
import Testing
@testable import TestSupport
@testable import ytms

/// One page giving way to the next.
extension WindowTests {
    /// Halfway through the new page's coming in, the old one is out of sight: their words would be on top of each other.
    @Test func onlyOnePageIsInSight() async throws {
        var library = Self.small
        library.moreHome = 12
        try await TestWindow.with(library, animates: true) { ytms in
            try await ytms.open("home")
            try await ytms.scroll(try #require(ytms.page), to: 0.4)
            NotificationCenter.default.post(name: .devUI, object: nil, userInfo: ["page": "liked"])
            for _ in 0..<12 {
                try await Task.sleep(for: .milliseconds(20))
                #expect(ytms.pagesInSight <= 1)
            }
        }
    }
}

private extension TestWindow {
    /// The tall scroll views that aren't see-through, the sidebar's aside.
    var pagesInSight: Int {
        func opacity(_ layer: CALayer?) -> Float {
            var (layer, all) = (layer, Float(1))
            while let one = layer { (layer, all) = (one.superlayer, all * (one.isHidden ? 0 : one.opacity)) }
            return all
        }
        func scrollViews(_ view: NSView) -> [NSScrollView] {
            (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews)
        }
        return scrollViews(window.contentView!)
            .filter { $0.frame.height > 400 && $0.frame.width > 500 && opacity($0.layer) > 0.01 }.count
    }
}
