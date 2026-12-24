import Foundation
import Synchronization
import Testing
import YTMKit
@testable import ytms

/// Signed out is signed out: nothing of the account stays on this Mac, or comes back.
@MainActor struct PrivacyTests {
    @Test func anAnswerAfterSigningOutDoesNotSaveTheSessionAgain() async {
        let kept = Kept()
        let sessions = SavedSessions { cookies, key in kept.values.withLock { $0[key] = cookies }; return true }
        sessions.save("one", as: "a")
        sessions.save("two", as: "b")
        sessions.forget("a")
        sessions.save("late", as: "a")
        await sessions.settle()
        #expect(kept.values.withLock { $0 } == ["b": "two"])
    }

    @Test func signingOutForgetsThatAccountsSearchesAndPlaysAlone() throws {
        let database = try AppDatabase()
        let song = ShelfItem.track(Track(videoID: "a", title: "A", artists: [], album: nil, duration: nil, thumbnails: [],
                                         isExplicit: false))
        for account in ["mine", "other"] {
            try database.addSearch("queen", for: account, keeping: 5)
            try database.addRecentlyPlayed(song, for: account, keeping: 5)
        }
        try database.forgetRecents(of: ["mine"])
        #expect(try database.searches(for: "mine", limit: 5).isEmpty)
        #expect(try database.recentlyPlayed(for: "mine", limit: 5).isEmpty)
        #expect(try database.searches(for: "other", limit: 5) == ["queen"])
        #expect(try database.recentlyPlayed(for: "other", limit: 5).count == 1)
    }

    /// Older versions left answers there with the session they were asked for with.
    @Test func theOldCacheIsDeleted() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appending(path: "fsCachedData"), withIntermediateDirectories: true)
        for name in ["Cache.db", "Cache.db-wal", "Cache.db-shm", "fsCachedData/one"] {
            try Data("secret".utf8).write(to: folder.appending(path: name))
        }
        _ = CoverCache.make(in: folder)
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(left.filter { $0 != "Covers" } == [])
    }

    /// A broken file used to mean a new, empty database in memory on every launch: nothing was kept from then on.
    @Test func aDamagedDatabaseIsPutAside() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "ytms.sqlite"), broken = Data(repeating: 7, count: 9000)
        try broken.write(to: file)
        try AppDatabase.open(file).addSearch("queen", for: "", keeping: 5)
        #expect(try AppDatabase.open(file).searches(for: "", limit: 5) == ["queen"], "the next launch has it")
        #expect(try Data(contentsOf: folder.appending(path: "ytms.sqlite.damaged")) == broken)
    }

    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private final class Kept: Sendable { let values = Mutex<[String: String]>([:]) }
}
