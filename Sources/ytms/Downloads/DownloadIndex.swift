import Foundation
import YTMKit

/// Matches from the local downloads index when searching offline.
struct DownloadSearchResults: Equatable, Sendable {
    var songs: [Track] = []
    var items: [DownloadItem] = []

    var isEmpty: Bool { songs.isEmpty && items.isEmpty }
}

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

    /// The saved index; empty when there's none (or it can't be read).
    static func read(from url: URL) -> DownloadIndex {
        guard let data = try? Data(contentsOf: url) else { return DownloadIndex() }
        return (try? JSONDecoder().decode(DownloadIndex.self, from: data)) ?? DownloadIndex()
    }

    func write(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    /// Searches downloaded songs, albums, and playlists on disk matching every word in `query`.
    func search(_ query: String, filter: SearchFilter? = nil) -> DownloadSearchResults {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !terms.isEmpty else { return DownloadSearchResults() }

        let wantSongs = filter == nil || filter == .songs || filter == .artists
        let wantAlbums = filter == nil || filter == .albums || filter == .artists
        let wantPlaylists = filter == nil || filter == .playlists

        var matchedSongs: [Track] = []
        if wantSongs {
            let ready = songs.values.filter { $0.file != nil }
            let filtered = ready.filter { song in
                let haystack = filter == .artists
                    ? [song.artist]
                    : [song.title, song.artist, song.album ?? ""]
                return terms.allSatisfy { term in haystack.contains { $0.localizedStandardContains(term) } }
            }
            matchedSongs = filtered
                .sorted { lhs, rhs in
                    let lhsTitle = terms.allSatisfy { lhs.title.localizedStandardContains($0) }
                    let rhsTitle = terms.allSatisfy { rhs.title.localizedStandardContains($0) }
                    if lhsTitle != rhsTitle { return lhsTitle }
                    return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
                }
                .map(\.track)
        }

        var matchedItems: [DownloadItem] = []
        if wantAlbums || wantPlaylists {
            matchedItems = items.filter { item in
                guard (item.kind == .album && wantAlbums) || (item.kind == .playlist && wantPlaylists) else {
                    return false
                }
                guard item.videoIDs.contains(where: { songs[$0]?.file != nil }) else { return false }
                let haystack = filter == .artists ? [item.subtitle] : [item.title, item.subtitle]
                return terms.allSatisfy { term in haystack.contains { $0.localizedStandardContains(term) } }
            }
        }

        return DownloadSearchResults(songs: matchedSongs, items: matchedItems)
    }
}
