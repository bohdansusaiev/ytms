import Foundation
import Testing
@testable import YTMKit
@testable import ytms

/// One thing in or out of the library: at once, without the whole library again, and back where it was.
@MainActor struct LibraryChangeTests {
    private func song(_ id: String) -> ShelfItem {
        .track(Track(videoID: id, title: id, artists: [BrowseLink(name: "Marsh", browseID: "UC1")],
                     album: BrowseLink(name: "Home", browseID: "MPREb_1"), duration: nil, thumbnails: [],
                     isExplicit: false))
    }

    @Test func likedSongsHasNoLinkToShare() {
        func link(_ id: String) -> String? {
            PlaylistCard(browseID: id, title: "", subtitle: "", thumbnails: []).link?.absoluteString
        }
        #expect(link("VLPL1") == "https://music.youtube.com/playlist?list=PL1")
        #expect(link("VLLM") == nil)
    }

    @Test func outAndBackWhereItWas() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let index = LibraryIndex(root: folder), me = Identity(account: "a")
        #expect(index.set(song("a"), in: .songs, true) == nil, "nothing loaded: nothing to show it in")
        await index.restore(me, restricted: false)
        index.replace(.songs, with: ["a", "b", "c"].map(song), asOf: nil)
        index.set(song("new"), in: .songs, true)
        #expect(index.sections[.songs]?.map(\.id) == ["tnew", "ta", "tb", "tc"])
        #expect(index.savedDates["tnew"] != nil && index.savedDates["tb"] == nil)

        let place = try #require(index.set(song("b"), in: .songs, false))
        #expect(!index.savedIDs.contains("tb"))
        #expect(index.set(song("b"), in: .songs, false) == nil, "already out")
        index.set(place.item, in: .songs, true, at: place)
        #expect(index.sections[.songs]?.map(\.id) == ["tnew", "ta", "tb", "tc"])
        #expect(index.savedDates["tb"] == nil, "put back isn't saved today")

        await index.restore(me, restricted: false)   // written behind it, and read again in the same queue
        #expect(index.sections[.songs]?.map(\.id) == ["tnew", "ta", "tb", "tc"])
        #expect(index.savedDates["tnew"] != nil)
        // A change may never have got to YouTube Music, so the next launch asks, however new the file.
        let one = [song("a")]
        await index.refresh(olderThan: 3600) { $0 == .songs ? one : [] }.value
        #expect(index.sections[.songs]?.map(\.id) == ["ta"])
        index.forget(account: me.account)
    }

    /// A list asked for before a change doesn't have it: it doesn't bring back what was taken out meanwhile.
    @Test func aListFromBeforeTheChangeIsLeftOut() async {
        let index = LibraryIndex(root: .temporaryDirectory.appending(path: UUID().uuidString))
        await index.restore(Identity(account: "a"), restricted: false)
        index.replace(.songs, with: ["a", "b"].map(song), asOf: nil)
        let asked = index.edits[.songs]
        index.set(song("b"), in: .songs, false)
        index.replace(.songs, with: ["a", "b"].map(song), asOf: asked)
        #expect(index.sections[.songs]?.map(\.id) == ["ta"])
        index.replace(.songs, with: ["a", "c"].map(song), asOf: index.edits[.songs])
        #expect(index.sections[.songs]?.map(\.id) == ["ta", "tc"])
    }

    /// Signed out here, so every change is refused: it ends where it was, whatever Undo or a second click added.
    @Test func refusedItEndsWhereItWas() async {
        let account = Account(), me = Identity(account: UUID().uuidString)
        defer { account.library.forget(account: me.account) }
        await account.library.restore(me, restricted: false)
        account.library.replace(.songs, with: ["a", "b"].map(song), asOf: nil)
        let undo = UndoManager(), both = ["ta", "tb"]
        account.saver.undoManager = undo
        let out = account.setInLibrary(song("b"), false)
        #expect(!account.library.savedIDs.contains("tb"), "out at once")
        undo.undo()   // before the answer
        #expect(account.library.sections[.songs]?.map(\.id) == both)
        #expect(await out.value)
        await account.libraryEditsDone()
        #expect(account.library.sections[.songs]?.map(\.id) == both)
        #expect(await account.setInLibrary(song("b"), true, was: true, quietly: true).value, "Undo after the alert")
        #expect(await account.setInLibrary(song("b"), false).value)
        #expect(account.library.sections[.songs]?.map(\.id) == both)
        #expect(await !account.setInLibrary(song("c"), true).value)
        #expect(account.library.savedIDs == ["ta", "tb"] && account.libraryEdits.isEmpty)
        #expect(account.problem != nil)
    }

    @Test func whatTheBannerSays() {
        let artist = ShelfItem.artist(ArtistCard(browseID: "UC1", name: "Marsh", subtitle: "", thumbnails: []))
        #expect(PlaylistChange(library: song("a"), false).announcement == "Removed from Library")
        #expect(PlaylistChange(library: song("a"), true).announcement == "Added to Library")
        #expect(PlaylistChange(library: artist, false).announcement == "Unsubscribed from Marsh")
        #expect(PlaylistChange(library: artist, true).canUndo)
    }

    @Test func aSongKnowsItsAlbum() {
        #expect(song("a").track?.albumItem?.id == "aMPREb_1")
        #expect(song("a").track?.artists.first?.artistItem?.id == "rUC1")
    }
}
