import Foundation
import Testing
@testable import YTMKit
@testable import ytms

/// Downloads are only given up when they really are gone.
@MainActor
struct DownloadFailureTests {
    /// The download folder on a drive that wasn't connected at launch: every download was forgotten.
    @Test func aDriveThatsAwayKeepsItsDownloads() {
        var index = DownloadIndex()
        index.songs["a"] = DownloadedSong(videoID: "a", title: "A", artist: "",
                                          file: URL(filePath: "/Volumes/ytms-not-connected/ytms/A/Singles/A.m4a"))
        index.songs["b"] = DownloadedSong(videoID: "b", title: "B", artist: "", file: URL(filePath: "/nowhere/B.m4a"))
        index.items = [DownloadItem(id: "VLPL1", kind: .playlist, title: "", subtitle: "", videoIDs: ["a", "b"])]
        index.dropMissingFiles()
        #expect(index.items.map(\.videoIDs) == [["a"]], "one deleted from this Mac's own disk goes")
        #expect(DownloadIndex.isGone(URL(filePath: "/Volumes/\(startupDisk)/nowhere/B.m4a")), "a drive that's here")
    }

    private var startupDisk: String {
        (try? URL(filePath: "/").resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? "Macintosh HD"
    }

    /// A server error took the song out of its album for good.
    @Test func onlyASongThatCantBeHadIsGivenUp() {
        let passing: [any Error] = [YTMError.http(status: 500, message: ""), YTMError.signedOut,
                                    YTMError.loginRequired("bot"), DownloadError.interrupted, DownloadError.fileRefused,
                                    URLError(.timedOut), CocoaError(.fileWriteOutOfSpace)]
        #expect(!passing.contains(where: Downloads.isFinal))
        #expect(Downloads.isFinal(YTMError.unplayable("removed")) && Downloads.isFinal(DownloadError.streamOnly))
    }

    // MARK: - What Downloads does about it

    /// Downloads kept in a folder of the test's own, each song answered as `answer` says.
    private struct Setup {
        let folder = URL.temporaryDirectory.appending(path: "ytms-\(UUID().uuidString)")
        let youTube = PretendDownloads()
        let downloads: Downloads

        @MainActor init(savingTo songs: URL? = nil) {
            downloads = Downloads(indexURL: folder.appending(path: "downloads.json"),
                                  folder: songs ?? folder.appending(path: "songs"), fetch: youTube.fetch)
        }

        /// The index as the next launch finds it.
        @MainActor func relaunched() async -> Downloads {
            Downloads.saving.sync {}
            let next = Downloads(indexURL: folder.appending(path: "downloads.json"),
                                 folder: folder.appending(path: "songs"), fetch: youTube.fetch)
            await next.load()
            return next
        }

        func delete() {
            Downloads.saving.sync {}
            try? FileManager.default.removeItem(at: folder)
        }
    }

    private func tracks(_ ids: String...) -> [Track] {
        ids.map { Track(videoID: $0, title: "Song \($0)", artists: [], album: nil, duration: nil, thumbnails: [],
                        isExplicit: false) }
    }
    private let album = DownloadItem(id: "MPREb_1", kind: .album, title: "Album", subtitle: "", videoIDs: [])

    private func finish(_ downloads: Downloads) async {
        // By turns, not by the clock: in the whole run the main thread is shared with every other test.
        for _ in 0..<5000 where !downloads.progress.isEmpty { try? await Task.sleep(for: .milliseconds(2)) }
        #expect(downloads.progress.isEmpty, "still downloading")
    }

    /// With its drive unplugged, every song was fetched whole at each launch, and thrown away.
    @Test func nothingIsFetchedForAFolderThatIsntThere() async {
        let setup = Setup(savingTo: URL(filePath: "/Volumes/ytms-not-connected/ytms"))
        defer { setup.delete() }
        setup.downloads.download(album, tracks: tracks("a", "b", "c", "d"))
        await finish(setup.downloads)
        #expect(setup.youTube.asked.isEmpty)
        #expect(setup.downloads.problem != nil, "asked for, so it says so")
        #expect(setup.downloads.index.items.map(\.videoIDs) == [["a", "b", "c", "d"]], "all kept, for another time")
    }

    /// Each song that had failed put up the alert again at every launch.
    @Test func tryingAgainAtLaunchIsQuiet() async {
        let setup = Setup()
        defer { setup.delete() }
        setup.youTube.errors = ["a": YTMError.http(status: 500, message: "")]
        setup.downloads.download(album, tracks: tracks("a", "b"))
        await finish(setup.downloads)
        #expect(setup.downloads.problem?.contains("Song a") == true)

        let next = await setup.relaunched()
        next.resume()
        await finish(next)
        #expect(setup.youTube.asked.sorted() == ["a", "a", "b"], "only the one that isn't here")
        #expect(next.problem == nil)
        #expect(next.index.items.map(\.videoIDs) == [["a", "b"]])
    }

    /// A song that had failed counted as downloaded: menus offered only to remove it, and asking for it did nothing.
    @Test func askingAgainTriesAgain() async {
        let setup = Setup(), downloads = setup.downloads
        defer { setup.delete() }
        setup.youTube.errors = ["a": URLError(.timedOut), "c": URLError(.timedOut)]
        downloads.download(album, tracks: tracks("a", "b"))
        for track in tracks("c") { downloads.download(track) }
        #expect(downloads.contains("a") && downloads.contains(item: album.id), "on their way")
        await finish(downloads)
        #expect(!downloads.contains("a") && downloads.contains("b") && !downloads.contains("c"))
        #expect(!downloads.contains(item: album.id), "not all of it is here")

        setup.youTube.errors = [:]
        downloads.download(album, tracks: tracks("a", "b"))
        for track in tracks("c") { downloads.download(track) }
        await finish(downloads)
        #expect(downloads.contains("a") && downloads.contains("c") && downloads.contains(item: album.id))
        #expect(downloads.index.items.map(\.id) == ["c", album.id], "in the rows they had")
        #expect(setup.youTube.asked.sorted() == ["a", "a", "b", "c", "c"], "not the one that's here")
    }

    /// Remove Download on an album's own page took its row away and left its songs on the disk: the page's item for it
    /// lists no songs.
    @Test func removedOnItsPageAnAlbumTakesItsSongs() async {
        let setup = Setup(), downloads = setup.downloads
        defer { setup.delete() }
        downloads.download(album, tracks: tracks("a", "b"))
        downloads.download(tracks("b")[0])
        await finish(downloads)
        downloads.remove(album)
        #expect(downloads.index.items.map(\.id) == ["b"])
        #expect(Array(downloads.index.songs.keys) == ["b"], "but the one with a row of its own")
    }

    /// Cancelling a song and asking for it again: the first one's end isn't the second one's.
    @Test func aCancelledDownloadLeavesTheNextOneAlone() async throws {
        let setup = Setup(), downloads = setup.downloads
        defer { setup.delete() }
        setup.youTube.holds = true
        downloads.download(tracks("a")[0])
        while setup.youTube.asked.count < 1 { try await Task.sleep(for: .milliseconds(2)) }
        downloads.remove(videoID: "a")
        downloads.download(tracks("a")[0])
        while setup.youTube.asked.count < 2 || setup.youTube.ended < 1 { try await Task.sleep(for: .milliseconds(2)) }
        try await Task.sleep(for: .milliseconds(50))   // for the first one's end to reach Downloads
        #expect(downloads.contains("a"))
        setup.youTube.holds = false
        await finish(downloads)
        #expect(downloads.isDownloaded("a"))
    }

    /// The log people paste in public named the drive, the artist and the album.
    @Test func aFileErrorIsLoggedWithoutItsPath() throws {
        let file = URL(filePath: "/nowhere/Drive/Artist/Album/Song.m4a")
        let error = #expect(throws: (any Error).self) { try Data().write(to: file) }
        let line = Downloads.logged(try #require(error))
        #expect(line.hasPrefix("NSCocoaErrorDomain 4"))
        #expect(!line.contains("Artist") && !line.contains("Drive") && !line.contains("Song"))
        #expect(Downloads.logged(YTMError.http(status: 500, message: "")).contains("500"))
    }
}

/// YouTube, as `Downloads` asks it for a song's file.
private final class PretendDownloads: @unchecked Sendable {
    private let lock = NSLock()
    private var state = (asked: [String](), errors: [String: any Error](), holds: false, ended: 0)
    var asked: [String] { lock.withLock { state.asked } }
    /// Downloads that ended by being cancelled.
    var ended: Int { lock.withLock { state.ended } }
    var errors: [String: any Error] {
        get { lock.withLock { state.errors } }
        set { lock.withLock { state.errors = newValue } }
    }
    /// Whether a download goes on until it's cancelled, or this is false again.
    var holds: Bool {
        get { lock.withLock { state.holds } }
        set { lock.withLock { state.holds = newValue } }
    }

    func fetch(_ job: SongDownload, progress: @Sendable (Double) -> Void) async throws -> DownloadedSong {
        lock.withLock { state.asked.append(job.song.videoID) }
        while holds {
            do { try await Task.sleep(for: .milliseconds(2)) } catch {
                lock.withLock { state.ended += 1 }
                throw error
            }
        }
        if let error = errors[job.song.videoID] { throw error }
        try FileManager.default.createDirectory(at: job.folder, withIntermediateDirectories: true)
        var song = job.song
        song.file = job.folder.appending(path: song.videoID + ".m4a")
        try Data([1]).write(to: song.file!)
        return song
    }
}
