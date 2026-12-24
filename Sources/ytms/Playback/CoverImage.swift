import Foundation
import ImageIO
import Synchronization

extension URL {
    /// The picture here at most `maxPixels` across, whatever size and kind it came as, decoded now: for
    /// `Covers`, Now Playing and the widgets. YouTube answers a missing picture with a grey placeholder and a 404:
    /// not a cover.
    nonisolated func coverImage(maxPixels: Int) async -> CGImage? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceShouldCacheImmediately: true,
                       kCGImageSourceThumbnailMaxPixelSize: maxPixels] as CFDictionary
        guard let (data, response) = try? await URLSession.shared.data(from: self),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let source = CGImageSourceCreateWithData(data as CFData, nil)
        else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }
}

/// Every cover `ArtworkView` shows, decoded once, off the main thread. Handed to SwiftUI as a JPEG (as
/// `AsyncImage` does), a cover was decoded on the main thread each time it was drawn at a new size: while the
/// window resized into full screen, every cover on screen again, stalling it 0.3 s at a time.
enum Covers {
    /// How large a view needs its cover, in pixels. A few sizes, so that views share them; a picture that's smaller
    /// keeps its size.
    enum Size: Int {
        /// A row's, up to 48 pt.
        case row = 96
        /// A card's or a page's head's.
        case card = 400
        /// Now Playing's (`artwork(size: 1200)`) and banners.
        case full = 1200
    }

    private final class Key: NSObject, Sendable {
        let url: URL
        let size: Size

        init(_ url: URL, _ size: Size) { (self.url, self.size) = (url, size) }

        override var hash: Int { url.hashValue ^ size.rawValue }
        override func isEqual(_ other: Any?) -> Bool {
            (other as? Key).map { $0.url == url && $0.size == size } ?? false
        }
    }

    // NSCache is thread-safe; it also lets covers go when memory runs short.
    nonisolated(unsafe) private static let cache: NSCache<Key, CGImage> = {
        let cache = NSCache<Key, CGImage>()
        cache.totalCostLimit = 64 << 20
        return cache
    }()
    /// Covers on their way, so the views showing the same one (the bar, the window's wash, a video card's two
    /// layers) share one download and decode.
    private static let loading = Mutex<[Key: Task<CGImage?, Never>]>([:])

    static func cached(_ url: URL, _ size: Size = .full) -> CGImage? { cache.object(forKey: Key(url, size)) }

    static func image(for url: URL, _ size: Size = .full) async -> CGImage? {
        if let image = cached(url, size) { return image }
        let key = Key(url, size)
        let task = loading.withLock { loading in
            if let task = loading[key] { return task }
            let task = Task { await load(key) }
            loading[key] = task
            return task
        }
        return await task.value
    }

    private static func load(_ key: Key) async -> CGImage? {
        let image = await key.url.coverImage(maxPixels: key.size.rawValue)
        // Twice its bytes: once it's been drawn, Core Animation keeps a copy as large for as long as it's here.
        if let image { cache.setObject(image, forKey: key, cost: 2 * image.bytesPerRow * image.height) }
        loading.withLock { $0[key] = nil }
        return image
    }

    /// Nothing of ytms shows: what's in view keeps its covers, the rest are read from disk when they're next needed.
    /// Memory that's free by then goes back to macOS, which counts it as ytms's until it does.
    static func letGo() {
        cache.removeAllObjects()
        malloc_zone_pressure_relief(nil, 0)
    }
}
