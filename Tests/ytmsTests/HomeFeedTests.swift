import Foundation
import Testing
import YTMKit
@testable import ytms

@MainActor struct HomeFeedTests {
    private let root = URL.temporaryDirectory.appending(path: "ytms-home-\(UUID().uuidString)")
    private let mine = HomeFeed.Owner(identity: Identity(account: "me"), restricted: false)

    private func feed(_ title: String) -> HomeFeed {
        let mix = PlaylistCard(browseID: "VLmix", title: "Mix", subtitle: "", thumbnails: [])
        return HomeFeed(chips: [], shelves: [Shelf(title: title, items: [.playlist(mix)])], continuation: "more")
    }

    /// The next launch opens on the last feed: each account its own, and Restricted Mode's apart.
    @Test func theNextLaunchHasTheLastFeed() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        LibraryIndex(root: root).keepHome(feed("Listen again"), of: mine)
        var next: HomeFeed?
        for _ in 0..<100 where next == nil {   // written off the main thread
            try await Task.sleep(for: .milliseconds(10))
            next = LibraryIndex(root: root).homeFeed(of: mine)
        }
        #expect(next?.shelves.map(\.title) == ["Listen again"])
        #expect(next?.shelves.first?.items == feed("").shelves.first?.items)
        #expect(next?.continuation == "more")
        let library = LibraryIndex(root: root)
        #expect(library.homeFeed(of: .init(identity: Identity(account: "them"), restricted: false)) == nil)
        #expect(library.homeFeed(of: .init(identity: mine.identity, restricted: true)) == nil)
        #expect(library.homeFeed(of: .init(identity: nil, restricted: false)) == nil)
    }

    /// Signed out of, an account leaves no feed behind.
    @Test func goesWithItsAccount() {
        defer { try? FileManager.default.removeItem(at: root) }
        for _ in 0..<50 {   // read at once: the file was there still, about every other time
            let library = LibraryIndex(root: root)
            library.keepHome(feed("Listen again"), of: mine)
            library.forget(account: "me")
            #expect(library.homeFeed(of: mine) == nil)
            #expect(LibraryIndex(root: root).homeFeed(of: mine) == nil)
        }
    }

    @Test func isReadAgainAfterHalfAnHour() {
        var feed = feed("Listen again")
        #expect(feed.isFresh)
        feed.read = .now - 31 * 60
        #expect(!feed.isFresh)
    }
}
