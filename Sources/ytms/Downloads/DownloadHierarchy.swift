import Foundation
import YTMKit

enum DownloadFilter: String, CaseIterable, Hashable, Sendable {
    case all, songs, albums, artists, playlists

    var label: String {
        switch self {
        case .all: String(localized: "All")
        case .songs: String(localized: "Songs")
        case .albums: String(localized: "Albums")
        case .artists: String(localized: "Artists")
        case .playlists: String(localized: "Playlists")
        }
    }
}

enum DownloadSort: String, CaseIterable, Hashable, Sendable {
    case recent, title, artist, size

    var label: String {
        switch self {
        case .recent: String(localized: "Recently downloaded")
        case .title: String(localized: "Title")
        case .artist: String(localized: "Artist")
        case .size: String(localized: "Size")
        }
    }
}

struct DownloadedArtistGroup: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let artworkURL: URL?
    let videoIDs: [String]
    let totalSize: Int64
}

struct DownloadedAlbumGroup: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let artworkURL: URL?
    let videoIDs: [String]
    let totalSize: Int64
    let explicitItem: DownloadItem?
}

/// A breadcrumb level inside Library › Downloads hierarchical navigation.
enum DownloadNode: Identifiable, Hashable, Sendable {
    case playlist(id: String, title: String)
    case topSongs(id: String, title: String)
    case artist(id: String, name: String, playlistID: String?)
    case album(id: String, title: String, subtitle: String, playlistID: String?, artistID: String?)

    var id: String {
        switch self {
        case .playlist(let id, _): "p:\(id)"
        case .topSongs(let id, _): "top:\(id)"
        case .artist(let id, _, let playlistID): "r:\(playlistID ?? ""):\(id)"
        case .album(let id, _, _, let playlistID, let artistID): "a:\(playlistID ?? ""):\(artistID ?? ""):\(id)"
        }
    }

    var title: String {
        switch self {
        case .playlist(_, let title): title
        case .topSongs(_, let title): title
        case .artist(_, let name, _): name
        case .album(_, let title, _, _, _): title
        }
    }
}

/// Pure grouping, filtering, sorting, and hierarchical scoping over `DownloadIndex`.
enum DownloadHierarchy {
    static func totalSongCount(in index: DownloadIndex) -> Int {
        index.songs.values.filter { $0.file != nil }.count
    }

    static func totalSize(in index: DownloadIndex) -> Int64 {
        index.songs.values.compactMap(\.size).reduce(0, +)
    }

    static func summaryText(in index: DownloadIndex) -> String {
        let count = totalSongCount(in: index)
        let bytes = totalSize(in: index)
        let songs = count == 1 ? String(localized: "1 song") : String(localized: "\(count) songs")
        guard bytes > 0 else { return songs }
        return "\(songs) · \(bytes.formatted(.byteCount(style: .file)))"
    }

    static func items(in index: DownloadIndex, kind: DownloadItem.Kind? = nil, sort: DownloadSort) -> [DownloadItem] {
        let base = kind == nil ? index.items : index.items.filter { $0.kind == kind }
        return sortedItems(base, in: index, by: sort)
    }

    static func songs(in index: DownloadIndex, videoIDs: [String]? = nil, sort: DownloadSort) -> [DownloadedSong] {
        let ordered: [DownloadedSong]
        if let videoIDs {
            ordered = videoIDs.compactMap { index.songs[$0] }
        } else {
            var seen = Set<String>()
            var list: [DownloadedSong] = []
            for item in index.items {
                for id in item.videoIDs where seen.insert(id).inserted {
                    if let song = index.songs[id] { list.append(song) }
                }
            }
            for song in index.songs.values where seen.insert(song.videoID).inserted {
                list.append(song)
            }
            ordered = list
        }
        return sortedSongs(ordered, by: sort)
    }

    static func artists(in index: DownloadIndex, within videoIDs: [String]? = nil,
                        sort: DownloadSort) -> [DownloadedArtistGroup] {
        let pool = songs(in: index, videoIDs: videoIDs, sort: .recent)
        var canonicalIDByName: [String: String] = [:]
        for song in pool {
            for link in artistLinks(of: song) {
                if let browseID = link.browseID {
                    canonicalIDByName[link.name.lowercased()] = canonicalIDByName[link.name.lowercased()] ?? browseID
                }
            }
        }
        var order: [String] = []
        var names: [String: String] = [:]
        var art: [String: URL] = [:]
        var tracks: [String: [String]] = [:]
        var sizes: [String: Int64] = [:]

        for song in pool {
            for link in artistLinks(of: song) {
                let id = link.browseID ?? canonicalIDByName[link.name.lowercased()]
                    ?? (DownloadID.artist + link.name.lowercased())
                if names[id] == nil {
                    order.append(id)
                    names[id] = link.name
                }
                if art[id] == nil, let url = song.artworkURL { art[id] = url }
                if !(tracks[id]?.contains(song.videoID) ?? false) {
                    tracks[id, default: []].append(song.videoID)
                    sizes[id, default: 0] += song.size ?? 0
                }
            }
        }

        let groups = order.map { id in
            DownloadedArtistGroup(id: id, name: names[id] ?? "", artworkURL: art[id],
                                  videoIDs: tracks[id] ?? [], totalSize: sizes[id] ?? 0)
        }
        return switch sort {
        case .recent: groups
        case .title, .artist:
            groups.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .size:
            groups.sorted { $0.totalSize != $1.totalSize ? $0.totalSize > $1.totalSize
                : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    static func albums(in index: DownloadIndex, within videoIDs: [String]? = nil,
                       sort: DownloadSort) -> [DownloadedAlbumGroup] {
        let allowed = videoIDs.map(Set.init)
        var order: [String] = []
        var titles: [String: String] = [:]
        var subtitles: [String: String] = [:]
        var art: [String: URL] = [:]
        var tracks: [String: [String]] = [:]
        var explicit: [String: DownloadItem] = [:]
        var idByTitle: [String: String] = [:]
        var assignedSongs = Set<String>()

        for item in index.items where item.kind == .album {
            let scoped = allowed.map { set in item.videoIDs.filter { set.contains($0) } } ?? item.videoIDs
            guard !scoped.isEmpty else { continue }
            order.append(item.id)
            titles[item.id] = item.title
            subtitles[item.id] = item.subtitle
            if let url = item.artworkURL { art[item.id] = url }
            tracks[item.id] = scoped
            explicit[item.id] = item
            idByTitle[item.title.lowercased()] = item.id
            assignedSongs.formUnion(scoped)
        }

        for song in songs(in: index, videoIDs: videoIDs, sort: .recent) {
            guard !assignedSongs.contains(song.videoID),
                  let albumName = song.album, !albumName.isEmpty else { continue }
            let id = song.albumID ?? idByTitle[albumName.lowercased()] ?? ("local-album:" + albumName.lowercased())
            if titles[id] == nil {
                order.append(id)
                titles[id] = albumName
                subtitles[id] = song.artist
                idByTitle[albumName.lowercased()] = id
            }
            if art[id] == nil, let url = song.artworkURL { art[id] = url }
            if !(tracks[id]?.contains(song.videoID) ?? false) {
                tracks[id, default: []].append(song.videoID)
            }
        }

        let groups = order.map { id in
            let ids = tracks[id] ?? []
            let size = ids.reduce(Int64(0)) { $0 + (index.songs[$1]?.size ?? 0) }
            return DownloadedAlbumGroup(id: id, title: titles[id] ?? "", subtitle: subtitles[id] ?? "",
                                        artworkURL: art[id], videoIDs: ids, totalSize: size,
                                        explicitItem: explicit[id])
        }
        return switch sort {
        case .recent: groups
        case .title:
            groups.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .artist:
            groups.sorted { $0.subtitle.localizedStandardCompare($1.subtitle) == .orderedAscending }
        case .size:
            groups.sorted { $0.totalSize != $1.totalSize ? $0.totalSize > $1.totalSize
                : $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
    }

    /// Resolves the ordered video IDs belonging to a hierarchy node.
    static func videoIDs(for node: DownloadNode, in index: DownloadIndex) -> [String] {
        switch node {
        case .playlist(let id, _):
            return index.items.first { $0.id == id && $0.kind == .playlist }?.videoIDs ?? []
        case .topSongs(let id, _):
            return index.items.first { $0.id == id && $0.kind == .topSongs }?.videoIDs ?? []
        case .artist(let artistID, _, let playlistID):
            let base = playlistID.map { id in
                index.items.first { $0.id == id && $0.kind == .playlist }?.videoIDs ?? []
            }
            return artists(in: index, within: base, sort: .recent)
                .first { $0.id == artistID }?.videoIDs ?? []
        case .album(let albumID, _, _, let playlistID, let artistID):
            let base: [String]?
            if let artistID {
                base = videoIDs(for: .artist(id: artistID, name: "", playlistID: playlistID), in: index)
            } else if let playlistID {
                base = videoIDs(for: .playlist(id: playlistID, title: ""), in: index)
            } else {
                base = nil
            }
            return albums(in: index, within: base, sort: .recent)
                .first { $0.id == albumID }?.videoIDs ?? []
        }
    }

    private static func artistLinks(of song: DownloadedSong) -> [BrowseLink] {
        if let artists = song.artists, !artists.isEmpty {
            return artists.filter { !$0.name.isEmpty }
        }
        return song.artist.isEmpty ? [] : [BrowseLink(name: song.artist, browseID: nil)]
    }

    private static func sortedItems(_ items: [DownloadItem], in index: DownloadIndex,
                                    by sort: DownloadSort) -> [DownloadItem] {
        switch sort {
        case .recent: items
        case .title:
            items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .artist:
            items.sorted { $0.subtitle.localizedStandardCompare($1.subtitle) == .orderedAscending }
        case .size:
            items.sorted { lhs, rhs in
                let ls = lhs.videoIDs.reduce(Int64(0)) { $0 + (index.songs[$1]?.size ?? 0) }
                let rs = rhs.videoIDs.reduce(Int64(0)) { $0 + (index.songs[$1]?.size ?? 0) }
                return ls != rs ? ls > rs : lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
        }
    }

    private static func sortedSongs(_ songs: [DownloadedSong], by sort: DownloadSort) -> [DownloadedSong] {
        switch sort {
        case .recent: songs
        case .title:
            songs.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .artist:
            songs.sorted { $0.artist.localizedStandardCompare($1.artist) == .orderedAscending }
        case .size:
            songs.sorted { ($0.size ?? 0) != ($1.size ?? 0) ? ($0.size ?? 0) > ($1.size ?? 0)
                : $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
    }
}
