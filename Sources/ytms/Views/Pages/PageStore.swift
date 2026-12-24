import Foundation
import YTMKit

/// Pages opened lately, as they were left: opened again, or on the way Back, one shows there and then, and is read
/// again behind that. In memory only, and one account's: it all goes when another account's come.
@MainActor final class PageStore {
    enum Key: Hashable {
        case collection(String), artist(String), browse(String, params: String?)
    }

    struct Kept<Page> {
        var page: Page
        /// When YouTube Music sent it.
        var read: Date

        /// Under five minutes old: not worth reading again.
        var isFresh: Bool { abs(read.timeIntervalSinceNow) < 5 * 60 }
    }

    /// An album's or a playlist's page with the songs loaded so far.
    struct Collection {
        var page: CollectionPage
        var tracks: [Track]
        /// Every song is there.
        var isWhole: Bool
        /// The playlist's `PlaylistSaver.revision` when it was read: another since, and it's out of date.
        var revision: Int
    }

    private struct Entry {
        let page: Any
        let read: Date
        let songs: Int
    }

    private static let mostPages = 30
    private static let mostSongs = 10_000
    private var entries: [Key: Entry] = [:]
    /// The longest unused first.
    private var order: [Key] = []
    /// Goes up when another account's pages are to come: what a page still open from before hands in is left out.
    private(set) var era = 0

    func page<Page>(_ key: Key, as _: Page.Type = Page.self) -> Kept<Page>? {
        guard let entry = entries[key], let page = entry.page as? Page else { return nil }
        return Kept(page: page, read: entry.read)
    }

    func keep<Page>(_ kept: Kept<Page>, as key: Key, era: Int) {
        guard era == self.era else { return }
        let songs = (kept.page as? Collection)?.tracks.count ?? 0
        entries[key] = Entry(page: kept.page, read: kept.read, songs: songs)
        order.removeAll { $0 == key }
        order.append(key)
        var total = entries.values.reduce(0) { $0 + $1.songs }
        while order.count > 1, order.count > Self.mostPages || total > Self.mostSongs {
            total -= entries.removeValue(forKey: order.removeFirst())?.songs ?? 0
        }
    }

    /// A page changed from here, or gone: read anew next time.
    func forget(_ key: Key) {
        entries[key] = nil
        order.removeAll { $0 == key }
    }

    func forgetAll() {
        era += 1
        entries = [:]
        order = []
    }
}

extension [Shelf] {
    /// The same shelves with the same things in them; a shelf read again has another `id`.
    func says(theSameAs other: [Shelf]) -> Bool {
        count == other.count && zip(self, other).allSatisfy {
            $0.title == $1.title && $0.seeAll == $1.seeAll && $0.items == $1.items
        }
    }
}
