import CoreGraphics
import MediaPlayer
import Testing
@testable import ytms

struct NowPlayingTests {
    /// MediaPlayer asks for the cover off the main thread; a handler isolated to the main actor traps there.
    @MainActor @Test func artworkGivesItsImageOffTheMainThread() async throws {
        let context = try #require(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        nonisolated(unsafe) let artwork = Player.nowPlayingArtwork(image)
        #expect(artwork.bounds.size == CGSize(width: 4, height: 4))
        let size = await Task.detached { artwork.image(at: CGSize(width: 2, height: 2))?.size }.value
        #expect(size == CGSize(width: 4, height: 4))
    }

    @Test func albumCoverFitsMinimumWindow() {
        let layout = NowPlayingLayout.fit(in: CGSize(width: 980, height: 544), isVideo: false)

        #expect(layout.topPadding + layout.estimatedColumnHeight + layout.bottomPadding <= 544)
        let totalWidth = layout.leadingPadding + layout.controlsWidth + layout.columnSpacing
            + layout.panelWidth + layout.trailingPadding
        #expect(totalWidth <= 980)
        #expect(layout.coverSize.width == layout.coverSize.height)
        #expect(layout.coverSize.width >= 280)
    }

    @Test func videoCoverFitsMinimumWindow() {
        let layout = NowPlayingLayout.fit(in: CGSize(width: 980, height: 544), isVideo: true)

        #expect(layout.topPadding + layout.estimatedColumnHeight + layout.bottomPadding <= 544)
        let totalWidth = layout.leadingPadding + layout.controlsWidth + layout.columnSpacing
            + layout.panelWidth + layout.trailingPadding
        #expect(totalWidth <= 980)
        #expect(abs(layout.coverSize.height - layout.coverSize.width * 9 / 16) <= 1)
    }

    @Test(arguments: [false, true])
    func spaciousWindowPreservesDesignDimensions(isVideo: Bool) {
        let layout = NowPlayingLayout.fit(in: CGSize(width: 1280, height: 748), isVideo: isVideo)

        #expect(layout.coverSize == (isVideo ? CGSize(width: 600, height: 338) : CGSize(width: 380, height: 380)))
        #expect(layout.panelWidth == 304)
        #expect(layout.leadingPadding == 56)
        #expect(layout.trailingPadding == 16)
        #expect(layout.bottomPadding == 16)
        #expect(layout.columnSpacing == 48)
        #expect(layout.stackSpacing == 16)
        #expect(layout.transportSpacing == 22)
        #expect(layout.controlScale == 1)
    }

    @Test func largeWindowScalesArtworkControlsAndPanelProportionally() {
        let base = NowPlayingLayout.fit(in: CGSize(width: 1280, height: 748), isVideo: false)
        let large = NowPlayingLayout.fit(in: CGSize(width: 1920, height: 1080), isVideo: false)

        #expect(large.coverSize.width > base.coverSize.width)
        #expect(large.coverSize.width == large.coverSize.height)
        #expect(large.controlsWidth > base.controlsWidth)
        #expect(large.controlScale > 1)
        #expect(large.panelWidth > base.panelWidth)
        #expect(large.topPadding + large.estimatedColumnHeight + large.bottomPadding <= 1080)

        let pinnedMin = NowPlayingLayout.fit(in: CGSize(width: 1920, height: 1080), isVideo: false,
                                             panelWidth: WindowChrome.panelWidth)
        #expect(pinnedMin.panelWidth == WindowChrome.panelWidth)
    }
}

extension NowPlayingTests {
    @Test func queueOffsetsAreRelativeAndIdentifyOccurrences() {
        let songs = ["before", "repeat", "repeat"].map { QueueItem(videoID: $0, title: $0, artist: "Artist") }
        let snapshot = NowPlayingQueue.Snapshot(songs: songs, index: 1, duration: 90, elapsed: 12,
                                                speed: 1, playing: false, live: false, cover: nil)
        #expect(snapshot.identifier(at: -1) == songs[0].id.uuidString)
        #expect(snapshot.identifier(at: 0) == songs[1].id.uuidString)
        #expect(snapshot.identifier(at: 1) == songs[2].id.uuidString)
        #expect(snapshot.identifier(at: 2) == nil)
        #expect(snapshot.identifier(at: .min) == nil)
        #expect(snapshot.identifier(at: .max) == nil)
        #expect(snapshot.song(songs[2].id.uuidString) == songs[2])
        #expect(snapshot.song("repeat") == nil)
    }

    /// Apps ask for a picture once: with one name for both, they kept the small cover.
    @MainActor @Test func theSharpCoverReplacesTheSmallOne() throws {
        let center = MPNowPlayingInfoCenter.default()
        guard let adapter = NowPlayingQueue(center: center) else { return }   // Private API unavailable on this system.
        let songs = ["A", "B"].map {
            QueueItem(videoID: $0, title: $0, artist: "Artist", artworkURL: URL(string: "https://example.invalid/\($0)"))
        }
        func pictures(cover: CGImage?) throws -> [String?] {
            adapter.publish(.init(songs: songs, index: 0, duration: 90, elapsed: 0, speed: 1, playing: false, live: false,
                                  cover: cover), to: center, queueChanged: false)
            return try songs.map {
                try #require(adapter.content(center, identifier: $0.id.uuidString)).value(forKey: "artworkIdentifier") as? String
            }
        }
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        let small = try pictures(cover: nil), sharp = try pictures(cover: try #require(context?.makeImage()))
        #expect(small[0] != sharp[0] && sharp[0] != nil)
        #expect(small[1] == sharp[1])   // the next song's is still the same
    }

    @MainActor @Test func queueEditsRepublishWhilePaused() throws {
        let player = Player(resolve: { _ in throw CancellationError() })
        let songs = ["A", "B", "C"].map { QueueItem(videoID: $0, title: $0, artist: "Artist", duration: 120) }
        player.restore(SavedQueue(items: songs, index: 1, position: 42, source: nil))
        let center = MPNowPlayingInfoCenter.default()
        #expect(center.nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackQueueIndex] as? Int == 1)
        #expect(center.nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackQueueCount] as? Int == 3)
        guard let adapter = player.nowPlayingQueue else { return } // Private API unavailable on this system.
        let added = QueueItem(videoID: "D", title: "New", artist: "Singer", album: "Album", duration: 150)
        player.playNext([added])
        #expect(adapter.identifier(center, offset: 1) == added.id.uuidString)
        let item = try #require(adapter.content(center, identifier: added.id.uuidString))
        #expect(item.value(forKey: "title") as? String == "New")
        #expect(item.value(forKey: "trackArtistName") as? String == "Singer")
        #expect(item.value(forKey: "albumName") as? String == "Album")
        #expect(item.value(forKey: "duration") as? Double == 150)
        player.move(fromOffsets: [3], toOffset: 2)
        #expect(adapter.identifier(center, offset: 1) == songs[2].id.uuidString)
        player.clearUpcoming()
        #expect(adapter.identifier(center, offset: 1) == nil)
        #expect(adapter.content(center, identifier: added.id.uuidString) == nil)
        #expect(adapter.identifier(center, offset: 0) == songs[1].id.uuidString)
        #expect(center.nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackQueueCount] as? Int == 2)
        #expect(!player.isPlaying && player.position == 42)
    }
}
