import Foundation
import YTMKit

/// What's downloaded, as saved in Application Support/ytms/downloads.json.
struct DownloadIndex: Codable, Equatable, Sendable {
    /// Every song the items hold, by video id. A song two items share is downloaded once.
    var songs: [String: DownloadedSong] = [:]
    /// What Library › Downloads lists, newest first.
    var items: [DownloadItem] = []

    /// Takes a song out, and out of every item; an item left empty goes too.
    mutating func removeSong(_ videoID: String) {
        songs[videoID] = nil
        items = items.compactMap { item in
            var item = item
            item.videoIDs.removeAll { $0 == videoID }
            return item.videoIDs.isEmpty ? nil : item
        }
    }

    /// Forgets the songs whose file is gone (deleted in Finder, say).
    mutating func dropMissingFiles() {
        let gone = songs.values.filter { song in
            song.file.map { !FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) } ?? false
        }
        for song in gone { removeSong(song.videoID) }
    }

    /// The saved index; empty when there's none. One that can't be read (a newer ytms's, say) is kept beside it as
    /// downloads.unreadable.json, as the next save writes over it.
    static func read(from url: URL) -> DownloadIndex {
        guard let data = try? Data(contentsOf: url) else { return DownloadIndex() }
        if let index = try? JSONDecoder().decode(DownloadIndex.self, from: data) { return index }
        try? data.write(to: url.deletingPathExtension().appendingPathExtension("unreadable.json"), options: .atomic)
        return DownloadIndex()
    }

    func write(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}
