import SwiftUI
import YTMKit

/// An artist's page, as in the design: their picture over a blur of their banner with Play and
/// Shuffle, Top songs beside their latest video with the next ones under, then their albums, singles,
/// and who fans also like. A channel's page has its banner as it is and no Play (`ChannelHero`).
struct ArtistView: View {
    let browseID: String
    @State private var artist: ArtistPage?
    @State private var error: String?
    @State private var columns = 6
    @Environment(Player.self) private var player
    @Environment(Account.self) private var account
    @Environment(\.page) private var page
    /// When it was read, if it opened on the page from last time.
    private let kept: PageStore.Kept<ArtistPage>?
    private let era: Int

    init(browseID: String, kept: PageStore.Kept<ArtistPage>? = nil, era: Int = 0) {
        self.browseID = browseID
        self.kept = kept
        self.era = era
        _artist = State(initialValue: kept?.page)
    }

    var body: some View {
        SteadyScrollView {
            if let artist {
                // Not lazy: a page of a few shelves, as Search's.
                VStack(alignment: .leading, spacing: 28) {
                    if artist.isChannel {
                        ChannelHero(artist: artist, browseID: browseID)
                    } else {
                        ArtistHero(artist: artist, browseID: browseID)
                    }
                    if let top = artist.topSongs {
                        head(of: artist, songs: top)
                    }
                    ForEach(artist.sections) { shelf in
                        if shelf.id == artist.videos?.id {
                            ArtistVideos(shelf: shelf, source: artist.name, besideSongs: artist.topSongs != nil,
                                         columns: columns)
                        } else {
                            let videos = shelf.items.allSatisfy { $0.track?.isVideo == true }
                            ShelfView(shelf: shelf, columns: columns, startsRadio: videos && shelf.playsAlone,
                                      wide: videos)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)   // the width a lazy stack took: the columns go by it
                .padding(.horizontal, 4)
                .padding(.bottom, 24)
            }
        }
        .shelfColumns($columns)
        .pageStatus {
            if let error {
                ContentUnavailableView("Couldn't load this artist", systemImage: "wifi.exclamationmark",
                                       description: Text(error))
            } else if artist == nil {
                ProgressView()
            }
        }
        .navigationTitle(artist?.name ?? "")
        .environment(\.playOrigin, artist.map {
            .artist(ArtistCard(browseID: browseID, name: $0.name, subtitle: $0.isChannel ? "Channel" : "Artist",
                               thumbnails: $0.portrait.isEmpty ? $0.banner : $0.portrait))
        })
        .task(id: browseID) { await load() }
    }

    /// Top songs beside the latest video; above it where the page has no room for both (a narrow window with Up Next).
    @ViewBuilder private func head(of artist: ArtistPage, songs: [Track]) -> some View {
        let art = (artist.portrait.isEmpty ? artist.banner : artist.portrait).url(atLeast: 120)
        let top = ArtistTopSongs(artistID: browseID, tracks: songs, allSongs: artist.songsPlaylist,
                                 source: artist.name, artworkURL: art)
        if let shelf = artist.videos {
            let latest = LatestVideo(videos: shelf.items.compactMap(\.track), source: artist.name,
                                     startsRadio: shelf.playsAlone)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 28) {
                    top.frame(minWidth: 330, idealWidth: 330)   // its heading and buttons on one line
                    latest.frame(width: 400)
                }
                VStack(alignment: .leading, spacing: 28) {
                    top
                    latest.frame(maxWidth: 560)
                }
            }
        } else {
            top
        }
    }

    private func load() async {
        guard artist == nil || kept?.isFresh != true else { return }
        error = nil
        do {
            let new = try await ytm.artist(browseID)
            try Task.checkCancellation()
            account.pages.keep(.init(page: new, read: .now), as: .artist(browseID), era: era)
            // The same shelves again would only be drawn again, and what's unfolded would close.
            if artist?.shelves.says(theSameAs: new.shelves) != true { artist = new }
        } catch is CancellationError {
        } catch YTMError.gone {
            account.pages.forget(.artist(browseID))
            GonePage(player: player, account: account, page: page).leave(browseID)
        } catch where artist != nil {   // last time's stays
        } catch {
            self.error = error.localizedDescription
        }
    }
}

extension ArtistPage {
    /// Top songs: the page's first shelf, when it's songs (not videos, nor a podcast's episodes).
    var topSongs: [Track]? {
        guard let first = shelves.first, first.items.allSatisfy({ $0.track != nil && $0.track?.note == nil }),
              !first.items.allSatisfy({ $0.track?.isVideo == true }) else { return nil }
        return first.items.compactMap(\.track)
    }

    /// The shelves under the head in YouTube Music's order, but for Videos: first under Top songs (the newest
    /// beside them), else second, after a channel's Latest episodes. Top songs aren't among them.
    var sections: [Shelf] {
        let top = topSongs != nil ? shelves.first?.id : nil
        var rest = shelves.filter { $0.id != top && $0.id != videos?.id }
        if let videos { rest.insert(videos, at: top != nil ? 0 : min(1, rest.count)) }
        return rest
    }

    /// Their first shelf of videos only ("Videos", "Live performances"), not a podcast's episodes.
    var videos: Shelf? {
        shelves.first { $0.items.allSatisfy { $0.track?.isVideo == true && $0.track?.note == nil } }
    }
}
