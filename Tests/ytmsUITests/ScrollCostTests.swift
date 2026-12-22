import AppKit
import Testing
@testable import TestSupport
@testable import ytms

/// What scrolling costs the main thread, a frame at a time: a number to compare two builds by, not a test that fails.
///
/// 4 times down each page:
///
///     YTMS_SCROLL=4 swift test -c release -Xswiftc -enable-testing -Xswiftc -DDEBUG --filter scrollingCosts
extension WindowTests {
    nonisolated static let scrollRounds = ProcessInfo.processInfo.environment["YTMS_SCROLL"].flatMap(Int.init) ?? 0

    @Test(.enabled(if: scrollRounds > 0, "set YTMS_SCROLL to how many times to scroll down each page"),
          arguments: ["home", "liked", "playlists"])
    func scrollingCosts(page: String) async throws {
        var library = Self.library(of: 600)
        library.moreHome = 40
        library.liked = library.songs.map { song in   // as YouTube Music has them, each artist and album a link
            var song = song
            song.links = true
            return song
        }
        try await TestWindow.with(library, scrollBars: .overlay) { ytms in
            for round in 0..<Self.scrollRounds {
                try await ytms.open("downloads")
                try await ytms.open(page)
                let view = try #require(ytms.page)
                var frames: [Double] = [], y: CGFloat = 0
                while y < min((view.documentView?.frame.height ?? 0) - view.contentView.bounds.height, 12_000) {
                    y += 40   // a quick flick: 4,800 pt a second at 120 Hz
                    let before = TestWindow.cpuSeconds()
                    view.contentView.scroll(to: NSPoint(x: 0, y: y))
                    view.reflectScrolledClipView(view.contentView)
                    ytms.window.layoutIfNeeded()
                    CATransaction.flush()
                    try await Task.sleep(for: .milliseconds(4))   // covers come, and what they change
                    frames.append((TestWindow.cpuSeconds() - before) * 1000)
                }
                frames.sort()
                func at(_ part: Double) -> String {
                    guard !frames.isEmpty else { return "-" }
                    return String(format: "%.1f", frames[min(frames.count - 1, Int(Double(frames.count) * part))])
                }
                let mean = String(format: "%.2f", frames.reduce(0, +) / Double(max(1, frames.count)))
                print("scroll \(page) \(round): \(frames.count) frames, mean \(mean) ms, median \(at(0.5)),",
                      "95% \(at(0.95)),",
                      "worst \(at(1)), over 8.3 ms: \(frames.count { $0 > 8.3 })")
            }
        }
    }
}
