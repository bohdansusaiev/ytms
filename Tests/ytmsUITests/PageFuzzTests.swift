import AppKit
import Testing
@testable import TestSupport
@testable import ytms

/// Random libraries, window sizes and moves through the real window. Each rule here is one that a freeze broke.
extension WindowTests {
    static let libraryPages = ["playlists", "albums", "artists", "songs", "liked"]
    static let otherPages = ["home", "explore", "history", "downloads", "VLPL1", "MPREb_1", "UC1"]

    @Test(arguments: Fuzz.seeds(10)) func fuzzPages(seed: UInt64) async throws {
        var fuzz = Fuzz(seed: seed)
        let library = FakeYouTube.Library(&fuzz)
        let bars = fuzz.chance(75) ? NSScroller.Style.legacy : .overlay
        let size = NSSize(width: fuzz.int(980...1900), height: fuzz.int(600...1200))
        try await TestWindow.with(library, size: size, scrollBars: bars) { ytms in
            if fuzz.chance(30) { try await ytms.ask(["upNext": true]) }
            for name in [fuzz.pick(Self.libraryPages), fuzz.pick(Self.libraryPages + Self.otherPages)] {
                try await unlessStuck("seed \(seed), \(name), \(library.summary), \(size)") {
                    try await ytms.open(name)
                    let page = try #require(ytms.page, "\(name) doesn't scroll")
                    try await expectSteadyHeight(page, of: name, ytms, &fuzz)
                    try await expectSteadyEnd(page, of: name, ytms, &fuzz)
                }
            }
            let sidebar = try #require(ytms.sidebar)
            try await expectSteadyEnd(sidebar, of: "the sidebar", ytms, &fuzz)
        }
    }

    /// A page is as tall in a short window, with a scroll bar, as in a tall one without. Where it isn't, some window
    /// just between the two has a bar come and go without end (`SteadyScrollView`).
    private func expectSteadyHeight(_ page: NSScrollView, of name: String, _ ytms: TestWindow, _ fuzz: inout Fuzz) async throws {
        let size = ytms.window.contentLayoutRect.size
        func height() -> CGFloat { page.documentView?.frame.height ?? 0 }
        // As tall as the page and what's above it. Past a few screens it's a list, whose bar is always there.
        let whole = size.height - page.contentView.bounds.height + page.contentInsets.top + height()
        guard whole < 3500 else { return }
        try await ytms.resize(NSSize(width: size.width, height: whole + 60))
        let without = height()
        try await ytms.resize(NSSize(width: size.width, height: max(400, whole - 60)))
        #expect(height() == without, "\(name) is another height with a scroll bar")
        // And the sizes in between, where it only just fits.
        try await ytms.resize(NSSize(width: size.width, height: whole + CGFloat(fuzz.int(-12...12))))
        try await ytms.resize(size)
    }

    /// Scrolled to the end, the end stays where it is.
    private func expectSteadyEnd(_ view: NSScrollView, of name: String, _ ytms: TestWindow, _ fuzz: inout Fuzz) async throws {
        for part in [Double(fuzz.int(1...9)) / 10, 1, 1] { try await ytms.scroll(view, to: part) }
        let height = view.documentView?.frame.height ?? 0
        for _ in 0..<3 { try await ytms.settle() }
        #expect(view.documentView?.frame.height == height, "the end of \(name) keeps moving")
        try await ytms.scroll(view, to: 0)
    }
}

extension FakeYouTube.Library {
    /// Nothing, a few or thousands of things, with names short, long, right to left and empty-looking.
    init(_ fuzz: inout Fuzz) {
        func count() -> Int { fuzz.pick([0, 1, 2, fuzz.int(3...12), fuzz.int(13...60), fuzz.int(60...400), 2000]) }
        func name() -> String {
            fuzz.pick(["Trip", "A", "Songs for a very long drive home through the hills in the rain, part two", "🍓🍓",
                       "שירים", "夜のドライブ", "   ", "Line\nbreak", "é́́́", "100%"]) + " \(fuzz.int(1...999))"
        }
        func cards(_ kind: String) -> [FakeYouTube.Card] {
            (0..<count()).map { .init(id: "\(kind)\($0)", title: name(), subtitle: name()) }
        }
        func songs(_ kind: String) -> [FakeYouTube.Song] {
            (0..<count()).map { .init(id: "\(kind)\($0)", title: name(), artist: name(), album: name(),
                                      length: "\(fuzz.int(0...75)):\(fuzz.int(10...59))") }
        }
        self.init(playlists: cards("VLPL"), songs: songs("song"), liked: songs("liked"), albums: cards("MPREb_"),
                  artists: cards("UC"))
        // Small pages find more, but a long list in pages of one takes all day.
        pageSize = max(fuzz.pick([1, 25, 100]), [self.playlists, albums, artists].map(\.count).max()! / 40,
                       max(self.songs.count, liked.count) / 40)
    }

    var summary: String {
        "\(playlists.count) playlists, \(albums.count) albums, \(artists.count) artists, \(songs.count) songs, "
            + "\(liked.count) liked"
    }
}
