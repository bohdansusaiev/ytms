import AppKit
import MediaPlayer
import Synchronization

/// MediaPlayer's private MPNowPlayingPlaybackQueueDataSource. The public queue count and index
/// don't answer MediaRemote's requests for actual items. Keep the ordinary Now Playing publisher
/// independent of this adapter, including on systems without these selectors.
final class NowPlayingQueue: NSObject, Sendable {
    struct Snapshot: Sendable {
        let songs: [QueueItem]
        let index: Int
        let duration: Double
        let elapsed: Double
        let speed: Float
        let playing: Bool
        let live: Bool
        let cover: CGImage?
        let timestamp = ProcessInfo.processInfo.systemUptime

        func identifier(at offset: Int) -> String? {
            guard offset >= -index, offset < songs.count - index else { return nil }
            return songs[index + offset].id.uuidString
        }

        func song(_ identifier: String) -> QueueItem? {
            guard let id = UUID(uuidString: identifier) else { return nil }
            if songs[index].id == id { return songs[index] }
            return songs.first { $0.id == id }
        }
    }

    // MediaPlayer calls back on its own queue. Never wait for the main thread from there.
    private let snapshot = Mutex<Snapshot?>(nil)
    private let itemClass: NSObject.Type

    init?(center: MPNowPlayingInfoCenter) {
        #if DEBUG
        if E2E.isOn { return nil }   // Now Playing is for the person's own player
        #endif
        let methods = ["initWithIdentifier:", "identifier", "setTitle:", "setTrackArtistName:", "setAlbumName:",
                       "setDuration:", "setElapsedTime:", "setPlaybackRate:", "setDefaultPlaybackRate:",
                       "setAlwaysLiveItem:", "setHasArtwork:", "setArtworkIdentifier:"]
        guard center.responds(to: NSSelectorFromString("setPlaybackQueueDataSource:")),
              center.responds(to: NSSelectorFromString("invalidatePlaybackQueue")),
              center.responds(to: NSSelectorFromString("setNowPlayingContentItem:")),
              let type = NSClassFromString("MPNowPlayingContentItem") as? NSObject.Type,
              methods.allSatisfy({ type.instancesRespond(to: NSSelectorFromString($0)) }) else { return nil }
        itemClass = type
        super.init()
        center.setValue(self, forKey: "playbackQueueDataSource")
    }

    /// MediaPlayer caches the current item separately. Invalidating the offsets alone leaves
    /// stale position and rate after a seek or pause, even when the public dictionary changed.
    @MainActor func publish(_ next: Snapshot?, to center: MPNowPlayingInfoCenter, queueChanged: Bool) {
        snapshot.withLock { $0 = next }
        let item = next.flatMap { content(center, identifier: $0.songs[$0.index].id.uuidString) }
        center.setValue(item, forKey: "nowPlayingContentItem")
        if queueChanged { center.perform(NSSelectorFromString("invalidatePlaybackQueue")) }
    }

    @objc(nowPlayingInfoCenter:contentItemIDForOffset:)
    func identifier(_ center: MPNowPlayingInfoCenter, offset: Int) -> String? {
        snapshot.withLock { $0?.identifier(at: offset) }
    }

    @objc(nowPlayingInfoCenter:contentItemForID:)
    func content(_ center: MPNowPlayingInfoCenter, identifier: String) -> NSObject? {
        guard let state = snapshot.withLock({ $0 }), let song = state.song(identifier) else { return nil }
        // The designated initializer consumes the +1 from alloc and returns an owned object.
        let allocated = (itemClass as AnyObject).perform(NSSelectorFromString("alloc")).takeUnretainedValue()
        let initialize = NSSelectorFromString("initWithIdentifier:")
        guard let item = allocated.perform(initialize, with: identifier)?.takeRetainedValue() as? NSObject else {
            return nil
        }
        let current = song.id == state.songs[state.index].id
        item.setValue(song.title, forKey: "title")
        item.setValue(song.artist, forKey: "trackArtistName")
        item.setValue(song.album, forKey: "albumName")
        item.setValue(current ? state.duration : song.duration ?? 0, forKey: "duration")
        item.setValue(current ? state.live : song.isLive == true, forKey: "alwaysLiveItem")
        if current {
            let rate = state.playing ? state.speed : 0
            let delta = ProcessInfo.processInfo.systemUptime - state.timestamp
            item.setValue(state.speed, forKey: "defaultPlaybackRate")
            item.setValue(rate, forKey: "playbackRate")
            item.setValue(state.elapsed + delta * Double(rate), forKey: "elapsedTime")
        }
        if song.artworkURL != nil {
            item.setValue(true, forKey: "hasArtwork")
            // A picture is asked for once: the sharp cover needs a name of its own to replace the small one.
            let isSharp = current && state.cover != nil
            item.setValue(isSharp ? "\(identifier)-sharp" : identifier, forKey: "artworkIdentifier")
        }
        return item
    }

    @objc(nowPlayingInfoCenter:artworkForContentItem:size:completion:)
    func artwork(_ center: MPNowPlayingInfoCenter, item: NSObject, size: CGSize,
                 completion: @escaping @Sendable (NSImage?, NSError?) -> Void) -> NSObject? {
        guard item.responds(to: NSSelectorFromString("identifier")),
              let id = item.value(forKey: "identifier") as? String,
              let state = snapshot.withLock({ $0 }), let song = state.song(id) else {
            completion(nil, nil)
            return nil
        }
        if song.id == state.songs[state.index].id, let cover = state.cover {
            completion(NSImage(cgImage: cover, size: .zero), nil)
        } else if let url = song.artworkURL {
            Task {
                let image = await Covers.image(for: url.artwork(size: 300).unboxed)
                completion(image.map { NSImage(cgImage: $0, size: .zero) }, nil)
            }
        } else {
            completion(nil, nil)
        }
        return nil
    }
}
