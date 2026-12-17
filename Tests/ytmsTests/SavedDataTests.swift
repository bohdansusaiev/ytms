import Foundation
import SQLite3
import Testing
import WidgetShared
import YTMKit
@testable import ytms

/// What 0.0.25 saved, with only the keys it always wrote. A newer ytms reads all of it: a type that gains a property
/// these don't have fails here (AGENTS.md, Saved data). Never edit a sample to make it pass; add one for a new format.
@MainActor struct SavedDataTests {
    private nonisolated static let track = #"""
        {"videoID":"v","title":"T","artists":[{"name":"A"}],"thumbnails":[{"url":"https://a.test/1","width":1,"height":1}],
         "isExplicit":false,"isVideo":false}
        """#
    private nonisolated static let items = [
        #"{"track":{"_0":\#(track)}}"#,
        #"""
        {"album":{"_0":{"browseID":"MPREb_1","title":"T","subtitle":"","artists":[],"thumbnails":[],"isExplicit":false}}}
        """#,
        #"{"playlist":{"_0":{"browseID":"VL1","title":"T","subtitle":"","thumbnails":[],"isEditable":false}}}"#,
        #"{"artist":{"_0":{"browseID":"UC1","name":"N","subtitle":"","thumbnails":[]}}}"#,
        #"{"button":{"_0":{"title":"T","browseID":"FE1"}}}"#
    ]
    private nonisolated static let song = #"{"videoID":"v","title":"T","artist":"A","isVideo":false,"isAutoplay":false}"#

    private func read<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    /// Recently played and the library's pages.
    @Test(arguments: items) func items(json: String) throws {
        _ = try read(ShelfItem.self, json)
    }

    @Test func homeFeed() throws {
        let shelf = #"{"title":"S","items":[\#(Self.items.joined(separator: ","))],"seeAll":{"browseID":"VL1"}}"#
        let feed = try read(HomeFeed.self, #"{"chips":[{"title":"C","params":"p"}],"shelves":[\#(shelf)],"read":0}"#)
        #expect(feed.shelves.first?.items.count == Self.items.count)
    }

    @Test func downloads() throws {
        let index = try read(DownloadIndex.self, #"""
            {"songs":{"v":{"videoID":"v","title":"T","artist":"A"}},
             "items":[{"id":"v","kind":"song","title":"T","subtitle":"","videoIDs":["v"]}]}
            """#)
        #expect(index.songs.count == 1 && index.items.count == 1)
    }

    @Test func settingsAndAccounts() throws {
        _ = try read(SoundSettings.self, #"{"matchesLoudness":true,"speed":1}"#)
        _ = try read(CrossfadeSettings.self, """
            {"enabled":true,"length":6,"curve":"equalPower","start":"smart","gaplessAlbums":true,"quickFadeOnSkip":true}
            """)
        _ = try read([SavedAccount].self, #"[{"id":"a","name":"N","channels":[{"pageID":"1","name":"B"}]}]"#)
        _ = try read(Identity.self, #"{"account":"a"}"#)
        _ = try read(LikeCountCache.self, #"{"entries":{"v":{"count":5,"fetchedAt":0},"hidden":{"fetchedAt":0}}}"#)
        for page in [#"{"home":{}}"#, #"{"allSongs":{}}"#, #"{"collection":{"_0":"VL1"}}"#] { _ = try read(SidebarItem.self, page) }
    }

    @Test func widgets() throws {
        _ = try read(WidgetSnapshot.self, #"""
            {"song":{"id":"v","title":"T","artist":"A"},"isPlaying":true,"position":0,"duration":1,"date":0,"upNext":[]}
            """#)
    }

    /// A database 0.0.25 left opens with everything still in it, whatever steps came after.
    @Test func database() throws {
        let file = URL.temporaryDirectory.appending(path: "ytms-\(UUID().uuidString)/ytms.sqlite")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var handle: OpaquePointer?
        #expect(sqlite3_open(file.path(percentEncoded: false), &handle) == SQLITE_OK)
        let saved = """
            CREATE TABLE queue (position INTEGER PRIMARY KEY, item TEXT NOT NULL);
            CREATE TABLE playback (id INTEGER PRIMARY KEY CHECK (id = 1), current INTEGER NOT NULL,
                                   seconds REAL NOT NULL, source TEXT);
            CREATE TABLE recently_played (account TEXT NOT NULL, id TEXT NOT NULL, item TEXT NOT NULL,
                                          PRIMARY KEY (account, id));
            CREATE TABLE recent_search (account TEXT NOT NULL, query TEXT NOT NULL COLLATE NOCASE,
                                        PRIMARY KEY (account, query));
            INSERT INTO queue VALUES (0, '\(Self.song)');
            INSERT INTO playback VALUES (1, 0, 12, 'Mix');
            INSERT INTO recently_played VALUES ('me', 'v', '\(Self.items[0])');
            INSERT INTO recent_search VALUES ('me', 'marsh');
            PRAGMA user_version = 3;
            """
        #expect(sqlite3_exec(handle, saved, nil, nil, nil) == SQLITE_OK)
        sqlite3_close(handle)
        let database = try AppDatabase(at: file)
        #expect(try database.savedQueue()?.items.count == 1)
        #expect(try database.recentlyPlayed(for: "me", limit: 9).count == 1)
        #expect(try database.searches(for: "me", limit: 9) == ["marsh"])
    }
}
