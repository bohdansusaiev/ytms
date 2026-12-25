import Foundation
import Testing
import YTMKit
@testable import ytms

struct Phase6Tests {
    private func track(_ id: String) -> Track {
        Track(videoID: id, title: "Song \(id)",
              artists: [BrowseLink(name: "Tycho", browseID: "UC_TYCHO")],
              album: BrowseLink(name: "Dive", browseID: "MPRE_DIVE"),
              duration: 200, thumbnails: [], isExplicit: false)
    }

    @Test func topSongsSnapshotSelection() {
        let shortShelf = (1...5).map { track("v\($0)") }
        let expanded = (1...15).map { track("v\($0)") } + [track("v1")]

        let pickedFromExpanded = TopSongsSnapshot.select(displayed: shortShelf, expanded: expanded)
        #expect(pickedFromExpanded.count == 10)
        #expect(pickedFromExpanded.map(\.videoID) == (1...10).map { "v\($0)" })

        // Falls back to displayed shelf when expanded fetch fails (nil).
        let fallback = TopSongsSnapshot.select(displayed: shortShelf, expanded: nil)
        #expect(fallback.map(\.videoID) == (1...5).map { "v\($0)" })

        // Uses displayed directly when it already has >= 10 tracks (and deduplicates).
        let fullShelf = (1...12).map { track("d\($0)") }
        let pickedDirect = TopSongsSnapshot.select(displayed: fullShelf, expanded: expanded)
        #expect(pickedDirect.map(\.videoID) == (1...10).map { "d\($0)" })
    }

    @MainActor @Test func topSongsSnapshotSharedOwnershipAndSummary() {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ytms-top10-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let downloads = Downloads(indexURL: folder.appending(path: "downloads.json"), folder: folder,
                                  fetch: { _, _ in throw URLError(.notConnectedToInternet) })

        let t1 = track("t1")
        let t2 = track("t2")
        downloads.download(t1)
        let snapshot = TopSongsSnapshot.makeItem(artistID: "UC_TYCHO", artistName: "Tycho",
                                                 artworkURL: nil, tracks: [t1, t2])
        #expect(snapshot.id == "top10:UC_TYCHO")
        #expect(snapshot.kind == .topSongs)
        #expect(snapshot.summary == "Top songs · Tycho · 2 songs")

        downloads.download(snapshot, tracks: [t1, t2])
        #expect(downloads.index.items.count == 2)
        #expect(downloads.index.songs.count == 2)

        // Removing the Top 10 snapshot preserves independently downloaded t1 and removes unshared t2.
        downloads.remove(snapshot)
        #expect(downloads.index.songs["t1"] != nil)
        #expect(downloads.index.songs["t2"] == nil)
        #expect(downloads.index.items.map(\.id) == ["t1"])
    }
}
