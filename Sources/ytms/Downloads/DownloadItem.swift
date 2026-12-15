import Foundation
import YTMKit

/// A row of Library › Downloads: a song downloaded on its own, or an album or playlist downloaded
/// whole (its songs, in order).
struct DownloadItem: Codable, Hashable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable {
        case song, album, playlist, topSongs

        /// A Top 10 is saved as a playlist, and known again by its id: ytms 0.0.19 and older can't read a kind they
        /// don't know, take the whole list for empty, and save that.
        func encode(to encoder: any Encoder) throws {
            var value = encoder.singleValueContainer()
            try value.encode(self == .topSongs ? Kind.playlist.rawValue : rawValue)
        }
    }

    /// The song's video id, or the album's (`MPREb_…`) or playlist's (`VL…`) browse id.
    let id: String
    let kind: Kind
    var title: String
    /// The artist, or the playlist's owner; may be empty.
    var subtitle: String
    var artworkURL: URL?
    var videoIDs: [String]

    /// "Album · Marsh · 11 songs", "Playlist · 24 songs", "Song · Ólafur Arnalds".
    var summary: String {
        let count = videoIDs.count == 1 ? "1 song" : "\(videoIDs.count) songs"
        let parts = switch kind {
        case .song: ["Song", subtitle]
        case .album: ["Album", subtitle, count]
        case .playlist: ["Playlist", subtitle, count]
        case .topSongs: ["Top songs", subtitle, count]
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Its card in Recently played and in search.
    var card: ShelfItem {
        let art = artworkURL.map { [Thumbnail(url: $0, width: 544, height: 544)] } ?? []
        let by = [subtitle].filter { !$0.isEmpty }
        return switch kind {
        case .song:
            .track(Track(videoID: id, title: title, artists: by.map { BrowseLink(name: $0, browseID: nil) },
                         album: nil, duration: nil, thumbnails: art, isExplicit: false))
        case .album:
            .album(AlbumCard(browseID: id, title: title, subtitle: (["Album"] + by).joined(separator: " • "),
                             artists: [], thumbnails: art, isExplicit: false))
        case .playlist:
            .playlist(PlaylistCard(browseID: id, title: title, subtitle: (["Playlist"] + by).joined(separator: " • "),
                                   thumbnails: art))
        case .topSongs:
            .playlist(PlaylistCard(browseID: id, title: title, subtitle: (["Top songs"] + by).joined(separator: " • "),
                                   thumbnails: art))
        }
    }
}

extension DownloadItem {
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let id = try values.decode(String.self, forKey: .id)
        let kind = try values.decode(Kind.self, forKey: .kind)
        self.init(id: id, kind: id.hasPrefix(DownloadID.topSongs) ? .topSongs : kind,
                  title: try values.decode(String.self, forKey: .title),
                  subtitle: try values.decode(String.self, forKey: .subtitle),
                  artworkURL: try values.decodeIfPresent(URL.self, forKey: .artworkURL),
                  videoIDs: try values.decode([String].self, forKey: .videoIDs))
    }
}

/// Ids made up here for groups of downloads: YouTube Music has no page for them, so their cards open Downloads.
enum DownloadID {
    static let topSongs = "top10:"
    /// An artist known only by name.
    static let artist = "local:"

    static func isLocal(_ id: String) -> Bool { id.hasPrefix(topSongs) || id.hasPrefix(artist) }
}
