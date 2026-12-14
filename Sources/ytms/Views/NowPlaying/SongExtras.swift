import Observation
import YTMKit

/// Lyrics and Related for the song playing, for Now Playing's tabs. The song's watch-next ids are
/// fetched once, each tab's page the first time it shows, and kept until another song plays.
@MainActor @Observable
final class SongExtras {
    /// The song these are for.
    private(set) var videoID: String?
    /// Nil while loading; `.success(nil)` when the song has no lyrics.
    private(set) var lyrics: Result<Lyrics?, any Error>?
    /// Nil while loading; `.success(nil)` when it has no Related tab.
    private(set) var related: Result<RelatedPage?, any Error>?
    /// Nil while loading; `.success(nil)` when the track has no description/credits.
    private(set) var trackDescription: Result<String?, any Error>?
    /// Nil while loading; `.success(nil)` when the track has no linked album.
    private(set) var albumDetails: Result<CollectionPage?, any Error>?
    /// Nil while loading; `.success(nil)` when the artist has no details page.
    private(set) var artistDetails: Result<ArtistPage?, any Error>?
    private struct LyricsKey: Hashable {
        let videoID: String
        let preference: LyricsPreference
    }

    private let tabs = SongRequest<String, WatchNext>()
    private let descriptions = SongRequest<String, String?>()
    private let lyricsRequests = SongRequest<LyricsKey, Lyrics?>()
    @ObservationIgnored private var ids: WatchNext?
    /// The source order `lyrics` was asked for: Settings › Lyrics › Source changing loads them again.
    @ObservationIgnored private var lyricsPreference: LyricsPreference?

    /// What the Lyrics tab shows for `videoID`: nil until it's loaded, or while another song's is showing.
    func lyrics(for videoID: String?) -> Result<Lyrics?, any Error>? {
        videoID == self.videoID ? lyrics : nil
    }

    func related(for videoID: String?) -> Result<RelatedPage?, any Error>? {
        videoID == self.videoID ? related : nil
    }

    func trackDescription(for videoID: String?) -> Result<String?, any Error>? {
        videoID == self.videoID ? trackDescription : nil
    }

    func albumDetails(for videoID: String?) -> Result<CollectionPage?, any Error>? {
        videoID == self.videoID ? albumDetails : nil
    }

    func artistDetails(for videoID: String?) -> Result<ArtistPage?, any Error>? {
        videoID == self.videoID ? artistDetails : nil
    }

    /// The song's lyrics from the sources in the order `preference` gives (see `YTMClient.lyrics`).
    func loadLyrics(for song: QueueItem?, preferring preference: LyricsPreference) async {
        guard !Task.isCancelled, let song else { return }
        let videoID = song.videoID
        begin(videoID)
        // Kept until another source is chosen; a failure is tried again the next time the tab shows.
        if case .success = lyrics, preference == lyricsPreference { return }
        lyricsPreference = preference
        lyrics = nil
        do {
            let id = try await tabIDs(videoID).lyricsID
            let key = LyricsKey(videoID: videoID, preference: preference)
            let value = try await lyricsRequests.value(for: key) {
                try await ytm.lyrics(id, title: song.title, artist: song.artist, album: song.album,
                                     duration: song.duration, preferring: preference)
            }
            if videoID == self.videoID, preference == lyricsPreference { lyrics = .success(value) }
        } catch where !Task.isCancelled && videoID == self.videoID && preference == lyricsPreference {
            devLog("lyrics: failed (\(error.localizedDescription))")
            lyrics = .failure(error)
        } catch {
            devLog("lyrics: cancelled or superseded")
        }
    }

    func loadRelated(for song: QueueItem?) async {
        guard !Task.isCancelled, let song else { return }
        let videoID = song.videoID
        begin(videoID)
        if case .success = related { return }   // a failure is tried again the next time the tab shows
        related = nil
        do {
            let id = try await tabIDs(videoID).relatedID
            var value: RelatedPage? = if let id { try await ytm.related(id) } else { nil }
            // The artist's own albums are the cover's Artist tab (as its About), not Related.
            value = value.map { page in
                RelatedPage(shelves: page.shelves.filter { !Self.isArtistDiscography($0, artist: song.artist) },
                            about: page.about)
            }
            if value?.shelves.isEmpty ?? true,
               let similar = try? await ytm.radio(videoID: videoID).tracks.filter({ $0.videoID != videoID }),
               !similar.isEmpty {
                // YouTube Music has nothing related (a long live set, an upload): its radio is what's like it, what
                // its Autoplay plays after it.
                value = RelatedPage(shelves: [Shelf(title: String(localized: "Similar to this"),
                                                    items: similar.map(ShelfItem.track))], about: value?.about)
            }
            if videoID == self.videoID { related = .success(value) }
        } catch where !Task.isCancelled && videoID == self.videoID {
            related = .failure(error)
        } catch {}
    }

    func loadTrackDescription(for videoID: String?) async {
        guard !Task.isCancelled, let videoID else { return }
        begin(videoID)
        if case .success = trackDescription { return }
        trackDescription = nil
        do {
            let value = try await descriptions.value(for: videoID) {
                try await ytm.trackDescription(videoID: videoID)
            }
            if videoID == self.videoID { trackDescription = .success(value) }
        } catch where !Task.isCancelled && videoID == self.videoID {
            trackDescription = .failure(error)
        } catch {}
    }

    func loadAlbumDetails(for song: QueueItem?) async {
        guard !Task.isCancelled, let song else { return }
        let videoID = song.videoID
        begin(videoID)
        if case .success = albumDetails { return }
        guard let albumID = song.albumID else {
            albumDetails = .success(nil)
            return
        }
        albumDetails = nil
        do {
            let value = try await ytm.collection(albumID)
            if videoID == self.videoID { albumDetails = .success(value) }
        } catch where !Task.isCancelled && videoID == self.videoID {
            albumDetails = .failure(error)
        } catch {}
    }

    func loadArtistDetails(for song: QueueItem?) async {
        guard !Task.isCancelled, let song else { return }
        let videoID = song.videoID
        begin(videoID)
        if case .success = artistDetails { return }
        guard let artistID = song.artistID else {
            artistDetails = .success(nil)
            return
        }
        artistDetails = nil
        do {
            let value = try await ytm.artist(artistID)
            if videoID == self.videoID { artistDetails = .success(value) }
        } catch where !Task.isCancelled && videoID == self.videoID {
            artistDetails = .failure(error)
        } catch {}
    }

    /// The artist's discography shelf: titled with their name, or "More from …".
    private static func isArtistDiscography(_ shelf: Shelf, artist: String) -> Bool {
        guard let title = shelf.title?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return false
        }
        let artist = artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return title.hasPrefix("more from ") || (!artist.isEmpty && title == artist)
    }

    /// Starts over when another song plays.
    private func begin(_ videoID: String) {
        guard videoID != self.videoID else { return }
        self.videoID = videoID
        ids = nil
        lyrics = nil
        related = nil
        trackDescription = nil
        albumDetails = nil
        artistDetails = nil
    }

    /// The song's watch-next tabs, asked once a song.
    func tabIDs(_ videoID: String) async throws -> WatchNext {
        begin(videoID)
        if let ids, videoID == self.videoID { return ids }
        let fetched = try await tabs.value(for: videoID) {
            try await ytm.watchNext(videoID: videoID)
        }
        if videoID == self.videoID { ids = fetched }
        return fetched
    }
}
