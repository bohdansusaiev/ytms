import Foundation
import YTMKit

/// A song in the downloads index: what to show and tag it with, and where its file is.
struct DownloadedSong: Codable, Hashable, Sendable {
    let videoID: String
    var title: String
    var artist: String
    var album: String?
    /// The cover as the list gave it; the file gets a 1200 px copy.
    var artworkURL: URL?
    /// Seconds.
    var duration: Double?
    /// Nil until it has downloaded.
    var file: URL?
    /// Bytes on disk.
    var size: Int64?
    /// As YouTube gave it, so the song plays offline at the same level as online.
    var loudnessDb: Double?
    // Older index files only have the formatted byline. Never split a name on punctuation.
    var artists: [BrowseLink]?
    var albumID: String?
    var isVideo: Bool?
    var isExplicit: Bool?
}

extension DownloadedSong {
    /// Saved by ytms 0.0.11 or older, which took an album row's plays and length for who it's by ("1 play, 4:13").
    var hasWrongArtist: Bool { artists == nil && artist.contains(/(^|, )\d+(:\d\d){1,2}$/) }

    init(_ track: Track) {
        self.init(videoID: track.videoID, title: track.title,
                  artist: track.artists.map(\.name).joined(separator: ", "), album: track.album?.name,
                  artworkURL: track.thumbnails.url(atLeast: 120), duration: track.duration,
                  artists: track.artists, albumID: track.album?.browseID, isVideo: track.isVideo,
                  isExplicit: track.isExplicit)
    }

    var track: Track {
        Track(videoID: videoID, title: title,
              artists: artists ?? (artist.isEmpty ? [] : [BrowseLink(name: artist, browseID: nil)]),
              album: album.map { BrowseLink(name: $0, browseID: albumID) }, duration: duration,
              thumbnails: artworkURL.map { [Thumbnail(url: $0, width: 120, height: 120)] } ?? [],
              isExplicit: isExplicit ?? false, isVideo: isVideo ?? false)
    }
}

extension DownloadIndex {
    /// Local artist IDs identify groups within Downloads only, never network destinations.
    var searchable: [ShelfItem] {
        let ready = songs.values.filter { $0.file != nil }.map(\.track).sorted {
            $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
        var results = items.filter { item in
            item.kind != .song && item.videoIDs.contains { songs[$0]?.file != nil }
        }.map(\.card)
        var canonicalIDByName: [String: String] = [:]
        for track in ready {
            for link in track.artists where !link.name.isEmpty {
                if let browseID = link.browseID {
                    canonicalIDByName[link.name.lowercased()] = canonicalIDByName[link.name.lowercased()] ?? browseID
                }
            }
        }
        var artists = Set<String>()
        for track in ready {
            results.append(.track(track))
            for link in track.artists where !link.name.isEmpty {
                let id = link.browseID ?? canonicalIDByName[link.name.lowercased()]
                    ?? (DownloadID.artist + link.name.lowercased())
                guard artists.insert(id).inserted else { continue }
                results.append(.artist(ArtistCard(browseID: id, name: link.name, subtitle: "",
                                                  thumbnails: track.thumbnails)))
            }
        }
        return results
    }
}
