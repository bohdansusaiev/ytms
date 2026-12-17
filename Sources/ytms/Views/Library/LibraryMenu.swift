import SwiftUI
import YTMKit

/// Add to Library or Remove from Library (an artist's: Subscribe or Unsubscribe), then its link, for a song, an album,
/// an artist or a playlist: the same wherever it's right-clicked.
struct LibraryMenu: View {
    let item: ShelfItem
    @Environment(Account.self) private var account

    var body: some View {
        if let isIn = account.isInLibrary(item) {
            Button(title(isIn), systemImage: symbol(isIn)) { account.setInLibrary(item, !isIn) }
        }
        if let link { PlaylistLinkItems(link: link) }
    }

    private func title(_ isIn: Bool) -> LocalizedStringKey {
        if item.isArtist { isIn ? "Unsubscribe" : "Subscribe" } else { isIn ? "Remove from Library" : "Add to Library" }
    }

    private func symbol(_ isIn: Bool) -> String {
        if item.isArtist { return isIn ? "person.badge.minus" : "person.badge.plus" }
        return isIn ? "bookmark.slash" : "bookmark"
    }

    /// A song's is in its own menu already (`SongMenu`).
    private var link: URL? {
        switch item {
        case .artist(let artist) where !DownloadID.isLocal(artist.browseID):
            URL(string: "https://music.youtube.com/channel/\(artist.browseID)")
        case .album(let album) where album.browseID.hasPrefix("MPRE"):
            URL(string: "https://music.youtube.com/browse/\(album.browseID)")
        case .playlist(let playlist): playlist.link
        default: nil
        }
    }
}

/// On an artist's card in search, where few have it: the account subscribes to them.
struct SubscribedBadge: ViewModifier {
    let item: ShelfItem
    @Environment(Account.self) private var account

    func body(content: Content) -> some View {
        content.overlay(alignment: .topLeading) {
            if case .artist(let artist) = item, account.library.subscribedIDs.contains(artist.browseID) {
                Image(systemName: "person.fill.checkmark")
                    .foregroundStyle(.secondary)
                    .padding(5)
                    .background(.regularMaterial, in: .circle)
                    .help("Subscribed")
                    .accessibilityLabel("Subscribed")
            }
        }
    }
}

/// What a song's row knows of its artists and its album, for their menus.
extension BrowseLink {
    var artistItem: ShelfItem? {
        browseID.map { .artist(ArtistCard(browseID: $0, name: name, subtitle: "", thumbnails: [])) }
    }
}

extension QueueItem {
    var artistItem: ShelfItem? { BrowseLink(name: artist, browseID: artistID).artistItem }
}

extension Track {
    var albumItem: ShelfItem? {
        guard let album, let id = album.browseID else { return nil }
        return .album(AlbumCard(browseID: id, title: album.name, subtitle: artists.map(\.name).joined(separator: ", "),
                                artists: artists, thumbnails: thumbnails, isExplicit: isExplicit))
    }
}

extension ArtistPage {
    func card(_ browseID: String) -> ArtistCard {
        ArtistCard(browseID: browseID, name: name, subtitle: subscribers.map { "\($0) subscribers" } ?? "",
                   thumbnails: portrait)
    }
}

extension ShelfItem {
    /// A downloaded album, as its row knows it.
    static func downloadedAlbum(_ id: String, _ title: String, _ artist: String, _ art: URL?) -> ShelfItem {
        let thumbnails = art.map { [Thumbnail(url: $0, width: 400, height: 400)] } ?? []
        return .album(AlbumCard(browseID: id, title: title, subtitle: artist, artists: [], thumbnails: thumbnails,
                                isExplicit: false))
    }
}
