import Foundation

/// Like counts from YouTube's public metadata, as saved in Application Support/ytms/like-counts.json. A count only
/// drifts over days, so each is good for a day: older ones are dropped as the file is read, and so from the next save.
/// A file that can't be read (a newer ytms's, say) counts as empty, and the next save writes over it.
struct LikeCountCache: Codable, Equatable, Sendable {
    var entries: [String: Entry] = [:]

    struct Entry: Codable, Equatable, Sendable {
        /// Nil for a video that doesn't show its count.
        var count: Int?
        var fetchedAt: Date
    }

    /// A day.
    static let ttl: TimeInterval = 24 * 60 * 60

    static func read(from url: URL) -> LikeCountCache {
        guard let data = try? Data(contentsOf: url),
              var cache = try? JSONDecoder().decode(LikeCountCache.self, from: data) else { return LikeCountCache() }
        cache.entries = cache.entries.filter { -$0.value.fetchedAt.timeIntervalSinceNow < ttl }
        return cache
    }

    func write(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}
