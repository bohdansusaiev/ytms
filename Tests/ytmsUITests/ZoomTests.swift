import AppKit
import Testing
@testable import TestSupport
@testable import ytms

extension WindowTests {
    /// Zooming, the page is laid out once, as it ends up: its covers don't swell and jump on the way.
    @Test(arguments: [false, true]) func aZoomingWindowLaysItsPageOutOnce(upNext: Bool) async throws {
        let albums = (1...80).map { FakeYouTube.Card(id: "MPREb_\($0)", title: "Album \($0)", subtitle: "Artist") }
        try await TestWindow.with(.init(albums: albums), scrollBars: .overlay) { ytms in
            let small = ytms.window.frame.size, big = NSSize(width: 1700, height: 1000)
            try await ytms.open("albums")
            try await ytms.ask(["upNext": upNext])
            defer { WindowZoom.shared.release() }
            for (from, to) in [(small, big), (big, small)] {
                WindowZoom.shared.hold(from: from, to: to)
                try await ytms.settle()
                var widths: Set<CGFloat> = [], heights: Set<CGFloat> = []
                for part in [0.25, 0.5, 0.75, 1] {
                    let size = NSSize(width: from.width + (to.width - from.width) * part,
                                      height: from.height + (to.height - from.height) * part)
                    ytms.window.setFrame(NSRect(origin: .zero, size: size), display: true)
                    try await ytms.settle()
                    let content = try #require(ytms.page?.documentView)
                    widths.insert(content.frame.width)
                    heights.insert(content.frame.height)
                }
                #expect(heights.count == 1, "laid out anew on the way: \(widths) \(heights)")
                WindowZoom.shared.release()
                try await ytms.settle()
                let content = try #require(ytms.page?.documentView)
                if to == big { #expect(heights == [content.frame.height], "the page changes as the zoom ends") }
                #expect(abs((ytms.page?.frame.width ?? 0) - to.width) < 60 || upNext, "the page goes by its window again")
            }
        }
    }
}
