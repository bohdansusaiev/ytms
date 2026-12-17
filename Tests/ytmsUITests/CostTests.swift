import AppKit
import Testing
@testable import TestSupport
@testable import ytms

/// What opening a page costs, by what it shouldn't go by. No limit in milliseconds: machines differ.
extension WindowTests {
    /// Only what shows is made, so a library fifty times the size opens about as fast.
    @Test func aBigLibraryOpensLikeASmallOne() async throws {
        let small = try await opening(Self.library(of: 60)), big = try await opening(Self.library(of: 3000))
        for (page, cost) in big {
            let usual = try #require(small[page])
            #expect(cost < usual * 3, "\(page): \(Int(cost * 1000)) ms with 3000 things, \(Int(usual * 1000)) with 60")
        }
    }

    /// An AppKit control in every row, such as a menu that only shows under the pointer, is built with each one all the
    /// same: it was a quarter of the time Liked Songs took to open.
    @Test(arguments: ["songs", "liked"]) func rowsHoldNoHiddenControls(page: String) async throws {
        try await TestWindow.with(Self.library(of: 60)) { ytms in
            @MainActor func views(_ view: NSView) -> Int { view.subviews.reduce(1) { $0 + views($1) } }
            try await ytms.open(page)
            let rows = try await ytms.pageElements.all.filter { $0.label.hasPrefix("Song ") && $0.role == "Button" }.count
            #expect(rows > 8)
            #expect(views(try #require(ytms.page?.documentView)) < rows)
        }
    }

    /// The main thread's work to open each page, the better of two.
    private func opening(_ library: FakeYouTube.Library) async throws -> [String: Double] {
        var costs: [String: Double] = [:]
        try await TestWindow.with(library) { ytms in
            for page in Self.libraryPages { try await ytms.open(page) }   // loaded once
            for page in Self.libraryPages + Self.libraryPages {
                let before = TestWindow.cpuSeconds()
                try await ytms.open(page)
                costs[page] = min(costs[page] ?? .infinity, TestWindow.cpuSeconds() - before)
            }
        }
        return costs
    }

    static func library(of count: Int) -> FakeYouTube.Library {
        func cards(_ id: String, _ name: String) -> [FakeYouTube.Card] {
            (1...count).map { .init(id: "\(id)\($0)", title: "\(name) \($0)", subtitle: "\($0) songs") }
        }
        let songs = (1...count).map {
            FakeYouTube.Song(id: "song\($0)", title: "Song \($0)", artist: "Artist \($0 % 50)", album: "Album", length: "3:21")
        }
        return .init(playlists: cards("VLPL", "Playlist"), songs: songs, liked: songs, albums: cards("MPREb_", "Album"),
                     artists: cards("UC", "Artist"), pageSize: max(100, count / 5))
    }
}
