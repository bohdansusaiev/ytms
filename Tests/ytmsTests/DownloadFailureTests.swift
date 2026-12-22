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
}
