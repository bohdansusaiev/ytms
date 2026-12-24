import SwiftUI
import YTMKit

/// An album's or a playlist's page: its head, then its songs; a long playlist's rest loads in
/// behind the first hundred.
struct CollectionView: View {
    let browseID: String
    @State private var page: CollectionPage?
    @State private var songs: PlaylistSongs
    /// The page as it was last time, until it's been read again.
    @State private var kept: PageStore.Kept<PageStore.Collection>?
    /// What's shown now, to keep on leaving.
    @State private var shown: PageStore.Kept<PageStore.Collection>?
    private let era: Int
    @State private var error: String?
    @State private var selection = RowSelection<SongRow.ID>()
    @FocusState private var searchingSongs: Bool
    /// Set while songs are dragged over the empty playlist.
    @State private var dropTarget: String?
    @Environment(Account.self) private var account
    @Environment(Player.self) private var player
    @Environment(\.page) private var pageShown

    init(browseID: String, kept: PageStore.Kept<PageStore.Collection>? = nil, era: Int = 0) {
        self.browseID = browseID
        self.era = era
        _kept = State(initialValue: kept)
        _shown = State(initialValue: kept)
        _page = State(initialValue: kept?.page.page)
        _songs = State(initialValue: PlaylistSongs(page: kept?.page.page, browseID: browseID,
                                                       tracks: kept?.page.tracks ?? []))
    }

    var body: some View {
        let displayed = songs.displayedTracks
        // The account's own playlist looks as it will from the start: its handles, its buttons and its Sort menu have
        // their places while its songs are still coming, and work once they can (`canShape`).
        let own = songs.card == nil ? nil : songs
        ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let page {
                        CollectionHeader(kicker: kicker(page), title: page.title,
                                         by: page.isAlbum || isPodcast ? page.artists : [],
                                         art: page.thumbnails.url(atLeast: 400),
                                         summary: summary(page),
                                         tracks: displayed, source: page.title,
                                         download: downloadItem(page), own: own,
                                         addSongs: songs.card == nil ? nil : { addSongs(scroller) })
                            .padding(.bottom, 16)
                        if songs.tracks.isEmpty && songs.card != nil {
                            noSongs
                        } else {
                            SongTable(tracks: displayed, source: page.title, numbered: page.isAlbum,
                                      selection: $selection, shaping: own)
                        }
                        if let card = songs.card {
                            PlaylistAddSongs(songs: songs, playlist: card, suggestions: page.suggestions,
                                             focus: $searchingSongs)
                                .padding(.top, songs.tracks.isEmpty ? 28 : 4)   // the table keeps room for drops
                                .id(Self.addSongsID)
                        }
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 24)
            }
            .keepsPlace()
        }
        .onDisappear(perform: keep)
        .contentShape(.rect)
        .onTapGesture { selection.clear() }   // the page around the table, as in Finder
        .pageStatus {
            if let error {
                ContentUnavailableView("Couldn't load this page", systemImage: "wifi.exclamationmark",
                                       description: Text(error))
            } else if page == nil {
                ProgressView()
            }
        }
        .task(id: songs.likeLookupIDs) { await songs.loadLikes() }
        .navigationTitle(page?.title ?? "")
        .environment(\.playOrigin, page.map(card))
        // Again after a song is saved to it or taken out from Save to Playlist, it's sorted, or a change here was
        // refused; the old page stays up meanwhile.
        .task(id: "\(browseID) \(account.saver.revision(of: browseID)) \(songs.reloads)") { await load() }
    }

    private static let addSongsID = "add songs"

    /// The account's own playlist with nothing in it yet.
    private var noSongs: some View {
        ContentUnavailableView {
            Label("No songs yet", systemImage: "music.note.list")
        } description: {
            Text("""
                Search below, add a suggestion, or drag songs here from anywhere in ytms. \
                ⇧⌘S saves the song that’s playing.
                """)
        }
        .padding(.vertical, -12)
        .background(.tint.opacity(dropTarget == nil ? 0 : 0.12), in: .rect(cornerRadius: 12))
        .onDrop(of: [SongDrag.type], delegate: PlaylistSongDrop(playlist: songs.card, target: $dropTarget) {
            songs.add($0, before: nil)
        })
    }

    /// Add Songs: down to the search, ready to type in.
    private func addSongs(_ scroller: ScrollViewProxy) {
        withMotion { scroller.scrollTo(Self.addSongsID, anchor: .top) }
        searchingSongs = true
    }

    /// Its card in Recently played: "Album • Marsh", "Playlist • its owner".
    private func card(_ page: CollectionPage) -> ShelfItem {
        let kind = page.subtitle.split(separator: " • ").first.map(String.init) ?? ""
        let subtitle = ([kind] + page.artists.map(\.name)).filter { !$0.isEmpty }.joined(separator: " • ")
        guard page.isAlbum else {
            return .playlist(PlaylistCard(browseID: browseID, title: page.title, subtitle: subtitle,
                                          thumbnails: page.thumbnails))
        }
        return .album(AlbumCard(browseID: browseID, title: page.title, subtitle: subtitle, artists: page.artists,
                                thumbnails: page.thumbnails, isExplicit: false))
    }

    private func load() async {
        let reload = songs.reloads
        defer { if !Task.isCancelled { songs.finishedLoading(revision: reload) } }
        let revision = account.saver.revision(of: browseID)
        let last = kept
        kept = nil
        if let last {
            let isCurrent = last.isFresh && last.page.isWhole && last.page.revision == revision
            // The account's own can be changed elsewhere, and is shaped here: always as YouTube Music has it now.
            songs.show(last.page.tracks, of: last.page.page, browseID: browseID, account: account,
                       complete: isCurrent && !last.page.page.isEditable)
            if isCurrent, !last.page.page.isEditable { return }
        }
        do {
            let first = try await ytm.collection(browseID)
            try Task.checkCancellation()
            error = nil   // a load that failed before, now fine
            var tracks = first.tracks, token = first.continuation, count = 0
            // Songs already up stay until all the new ones are here: a list cut to its first hundred would jump.
            let waits = songs.tracks.count > tracks.count && token != nil
            if !waits {
                page = first
                show(tracks, of: first, whole: token == nil, revision: revision)
                count = tracks.count
            }
            // ponytail: up to 50 more pages (~5,000 songs), one after another; load on scroll if
            // bigger playlists show up. Shown each time the list has doubled: every page's would draw it 50 times.
            for _ in 0..<50 {
                guard let next = token, let more = try? await ytm.collection(continuation: next) else { break }
                try Task.checkCancellation()
                tracks += more.tracks
                token = more.continuation
                if !waits, token != nil, tracks.count >= 2 * count {
                    show(tracks, of: first, whole: false, revision: revision)
                    count = tracks.count
                }
            }
            try Task.checkCancellation()
            if waits, token != nil, tracks.count < songs.tracks.count { return }   // cut short: the old list has more
            guard waits || tracks.count > count else { return }
            page = first
            show(tracks, of: first, whole: token == nil, revision: revision)
        } catch is CancellationError {
        } catch YTMError.gone {
            account.pages.forget(.collection(browseID))
            shown = nil
            GonePage(player: player, account: account, page: pageShown).leave(browseID)
        } catch where page == nil {
            self.error = error.localizedDescription
        } catch {}   // what's up stays
    }

    private func show(_ tracks: [Track], of page: CollectionPage, whole: Bool, revision: Int) {
        songs.show(tracks, of: page, browseID: browseID, account: account, complete: whole)
        shown = .init(page: .init(page: page, tracks: tracks, isWhole: whole, revision: revision), read: .now)
    }

    /// As it's left, songs moved or taken out here included.
    private func keep() {
        guard var shown else { return }
        shown.page.tracks = songs.tracks
        account.pages.keep(shown, as: .collection(browseID), era: era)
    }

    /// The account's own says how long it is, once every song is here (or was, last time).
    private func summary(_ page: CollectionPage) -> String {
        songs.canShape || songs.card != nil && shown?.page.isWhole == true ? songs.tracks.summary
            : dotted(page.summary ?? "")
    }

    /// Its row in Downloads; the songs are filled in as it downloads.
    private func downloadItem(_ page: CollectionPage) -> DownloadItem {
        DownloadItem(id: browseID, kind: page.isAlbum ? .album : .playlist, title: page.title,
                     subtitle: page.artists.map(\.name).joined(separator: ", "),
                     artworkURL: page.thumbnails.url(atLeast: 400), videoIDs: [])
    }

    /// YouTube Music's "Album • 2018" as the design writes it: "Album · 2018".
    /// The account's own playlist says whose it is; who sees it is beside its count, not here again.
    private func kicker(_ page: CollectionPage) -> String {
        if page.isEditable { return String(localized: "Playlist · by you") }
        return isPodcast && page.subtitle.isEmpty ? String(localized: "Podcast") : dotted(page.subtitle)
    }

    /// A podcast's page (`MPSP…`): its head names its channel, as an album's names its artist.
    private var isPodcast: Bool { browseID.hasPrefix("MPSP") }

    private func dotted(_ s: String) -> String {
        s.replacingOccurrences(of: " • ", with: " · ")
    }
}
