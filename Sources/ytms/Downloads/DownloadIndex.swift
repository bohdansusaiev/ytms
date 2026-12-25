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

    /// Forgets the songs whose file is gone (deleted in Finder, say). Not those on a drive that isn't connected.
    mutating func dropMissingFiles() {
        let gone = songs.values.filter { $0.file.map(Self.isGone) ?? false }
        for song in gone { removeSong(song.videoID) }
    }

    /// Whether `file` was deleted, rather than being on a drive that's away: then the file is most likely still there.
    static func isGone(_ file: URL) -> Bool {
        guard !FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return false }
        let parts = file.pathComponents   // "/", "Volumes", the drive, …
        guard parts.count > 3, parts[1] == "Volumes" else { return true }
        let drive = URL(filePath: "/Volumes", directoryHint: .isDirectory).appending(path: parts[2])
            .resolvingSymlinksInPath()   // the startup disk is a link to "/"
        return (try? drive.resourceValues(forKeys: [.isVolumeKey]).isVolume) == true
    }

    /// The rows that hold songs saved with a wrong artist, each with those songs.
    var wrongArtists: [(item: DownloadItem, songs: Set<String>)] {
        let wrong = Set(songs.values.filter(\.hasWrongArtist).map(\.videoID))
        return wrong.isEmpty ? [] : items.compactMap { item in
            let songs = wrong.intersection(item.videoIDs)
            return songs.isEmpty ? nil : (item, songs)
        }
    }

    /// Sets who songs are by, where the saved song doesn't have its artists' links yet.
    mutating func setArtists(_ artists: [String: [BrowseLink]]) {
        for (id, links) in artists where songs[id]?.artists == nil {
            songs[id]?.artist = links.map(\.name).joined(separator: ", ")
            songs[id]?.artists = links
        }
        for n in items.indices where items[n].kind == .song && artists[items[n].id] != nil {
            items[n].subtitle = songs[items[n].id]?.artist ?? items[n].subtitle
        }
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
