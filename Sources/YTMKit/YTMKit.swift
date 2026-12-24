import Foundation

/// YTMKit: the YouTube Music protocol (InnerTube transport, page parsers, stream resolution).
/// No UI; the app target depends on it. `YTMClient` is the whole public surface.
///
/// ```swift
/// let ytm = YTMClient()
/// let home = try await ytm.home()
/// let stream = try await ytm.stream(videoID: "BSTsnWoslP4")
/// let player = AVPlayer(url: stream.url)
/// ```
public actor YTMClient {
    let session: URLSession
    var context: RequestContext
    /// The signed-in session, when there is one (see `InnerTubeAuth`).
    var auth: (any InnerTubeAuth)?
    var web: WebConfig?
    var webTask: Task<WebConfig, Never>?
    /// Signed in: a visitor ID of no account's, for the anonymous app clients (`anonymousVisitorData`).
    var anonymousWeb: WebConfig?
    /// Per client name: whether googlevideo cuts its file URLs off at 1 MiB here.
    var cutOff: [String: Bool] = [:]
    /// The anonymous clients have been given a new visitor ID this run, their files having been refused.
    var renewedVisitor = false
    /// The signed-in account's Premium status, once `account()` has learned it.
    var isPremium: Bool?
    let solver: ChallengeSolver
    let visitors: VisitorStore?

    /// - Parameters:
    ///   - session: what every request goes through; it stores no cookies and no answers.
    ///   - hl, gl: language and country of titles and results.
    ///   - timeZone: sent as the web client does (YouTube Music uses it for "today" and history).
    ///   - restrictedMode: YouTube's Restricted Mode, which leaves explicit songs out.
    ///   - visitors: keeps the anonymous visitor ID between launches; without it each launch asks for one.
    public init(session: URLSession = YouTubeConnection.session, hl: String = "en", gl: String = "US",
                timeZone: TimeZone = .current, restrictedMode: Bool = false, auth: (any InnerTubeAuth)? = nil,
                visitors: VisitorStore? = nil) {
        self.session = session
        self.context = RequestContext(hl: hl, gl: gl, timeZone: timeZone, restricted: restrictedMode)
        self.auth = auth
        self.solver = ChallengeSolver(session: session)
        self.visitors = visitors
    }

    /// Sign in (a session) or out (nil); takes effect from the next request. What was learned
    /// about the last account (its visitor ID, Premium, whether its files play) is dropped.
    public func setAuth(_ auth: (any InnerTubeAuth)?) {
        if self.auth != nil { forgetVisitor() }   // at launch there's none yet, and the one kept is this account's
        self.auth = auth
        web = nil
        webTask = nil
        anonymousWeb = nil   // one visitor ID across two accounts would tie them together
        isPremium = nil
        cutOff[ClientProfile.webRemix.name] = nil
    }

    /// Restricted Mode on or off, from the next request.
    public func setRestrictedMode(_ on: Bool) {
        context.restricted = on
    }

    /// The home feed, or the feed for one of its mood chips.
    public func home(chip: MoodChip? = nil) async throws -> HomePage {
        var body: [String: JSON] = ["browseId": "FEmusic_home"]
        if let chip { body["params"] = .string(chip.params) }
        return Pages.home(try await call("browse", body))
    }

    /// More home shelves, from `HomePage.continuation`.
    public func home(continuation: String) async throws -> HomePage {
        Pages.homeContinuation(try await call("browse", ["continuation": .string(continuation)]))
    }

    /// What YouTube Music finds, and among everything or artists, the channel `query` names (`channel(named:)`).
    public func search(_ query: String, filter: SearchFilter? = nil) async throws -> SearchResults {
        var body: [String: JSON] = ["query": .string(query)]
        if let filter { body["params"] = .string(filter.params) }
        async let channel = filter == nil || filter == .artists ? channel(named: query) : nil
        let results = Pages.search(try await call("search", body), filtered: filter != nil)
        let found = try? await channel   // without it, the rest still shows
        try Task.checkCancellation()
        return found.map { results.adding($0, searched: query, filtered: filter != nil) } ?? results
    }

    /// Searches that complete `input`, and the artists, albums and songs it most likely means.
    public func searchSuggestions(_ input: String) async throws -> SearchSuggestions {
        Pages.searchSuggestions(try await call("music/get_search_suggestions", ["input": .string(input)]))
    }

    /// The next page of a filtered search, from `SearchResults.continuation`.
    public func search(continuation: String) async throws -> SearchResults {
        Pages.searchContinuation(try await call("search", ["continuation": .string(continuation)]))
    }

    /// An album's (`MPREb_…`) or a playlist's (`VL…`) page, with its first songs.
    public func collection(_ browseID: String) async throws -> CollectionPage {
        let v = try await call("browse", ["browseId": .string(browseID)])
        guard !Pages.isGone(v) else { throw YTMError.gone(browseID) }
        guard let page = Pages.collection(v, browseID: browseID) else {
            throw YTMError.badResponse("no album or playlist at \(browseID)")
        }
        return page
    }

    /// Explore (`FEmusic_explore`) or a page its buttons open (New releases, Charts, Moods &
    /// genres, one mood or genre: a `BrowseButton`'s id and params).
    public func browse(_ browseID: String, params: String? = nil) async throws -> BrowsePage {
        var body: [String: JSON] = ["browseId": .string(browseID)]
        if let params { body["params"] = .string(params) }
        return Pages.browse(try await call("browse", body))
    }

    /// Songs like `videoID`, it first: its radio (`RDAMVM…`), about fifty songs, then more with
    /// `radio(continuation:)`. A video's can start with only a few.
    public func radio(videoID: String) async throws -> RadioPage {
        Pages.radioPage(try await call("next", [
            "videoId": .string(videoID), "playlistId": .string("RDAMVM" + videoID), "params": "wAEB8gECeAE%3D",
            "enablePersistentPlaylistPanel": true, "isAudioOnly": true, "tunerSettingValue": "AUTOMIX_SETTING_NORMAL",
        ]))
    }

    /// A radio's next page, from `RadioPage.continuation`: it goes on as long as you listen.
    public func radio(continuation: String) async throws -> RadioPage {
        Pages.radioContinued(try await call("next", [
            "continuation": .string(continuation), "enablePersistentPlaylistPanel": true, "isAudioOnly": true,
        ]))
    }

    /// A list's own mix, as its Radio button plays it: an artist's (`ArtistPage.radio`, `RDEM…`).
    public func radio(playlistID: String) async throws -> [Track] {
        Pages.radio(try await call("next", [
            "playlistId": .string(playlistID), "params": "wAEB", "enablePersistentPlaylistPanel": true,
            "isAudioOnly": true,
        ]))
    }

    /// An artist's page (`UC…`).
    public func artist(_ browseID: String) async throws -> ArtistPage {
        let v = try await call("browse", ["browseId": .string(browseID)])
        guard !Pages.isGone(v) else { throw YTMError.gone(browseID) }
        guard let page = Pages.artist(v) else {
            throw YTMError.badResponse("no artist at \(browseID)")
        }
        return page
    }

    /// Every album, or every single and EP, of an artist: the page their shelf's `seeAll` (`MPAD…`) opens, a
    /// hundred at a time, then more of it with the `continuation` it gives. Or a channel's videos, playlists or
    /// episodes (`UC…` with params): as many as YouTube Music lists, 180, at once. Those params go with the visitor ID
    /// the channel's page was read with; with another, there's nothing on the page.
    public func discography(_ seeAll: SeeAll, continuation: String? = nil) async throws
        -> (items: [ShelfItem], continuation: String?) {
        var body: [String: JSON] = [:]
        if let continuation {
            body["continuation"] = .string(continuation)
        } else {
            body["browseId"] = .string(seeAll.browseID)
            if let params = seeAll.params { body["params"] = .string(params) }
        }
        let page = Pages.discography(try await call("browse", body), of: seeAll.browseID)
        guard continuation != nil || !page.items.isEmpty else {
            throw YTMError.badResponse("nothing at \(seeAll.browseID)")
        }
        return page
    }

    /// More of a playlist's songs, from `CollectionPage.continuation`.
    public func collection(continuation: String) async throws -> (tracks: [Track], continuation: String?) {
        Pages.playlist(try await call("browse", ["continuation": .string(continuation)]))
    }

    /// A `browse` response as it came (a page, or a `continuation`), or another `endpoint`'s: the dev harness saves
    /// them, to write parsers and fixtures from.
    public func rawBrowse(_ browseID: String?, params: String? = nil, continuation: String? = nil,
                          endpoint: String = "browse") async throws -> Data {
        var body: [String: JSON] = [:]
        if let browseID { body["browseId"] = .string(browseID) }
        if let params { body["params"] = .string(params) }
        if let continuation { body["continuation"] = .string(continuation) }
        return try await call(endpoint, body).data()
    }

    /// A URL AVPlayer can play for `videoID`. Resolve again once `expiresAt` has passed. With `opus`, Opus
    /// where the song has it: its `playlist` is for serving over HTTP, with its `opusInitSegment` and
    /// `opusFragment(of:at:)`, as AVFoundation won't take HLS segments from a resource loader.
    public func stream(videoID: String, opus: Bool = false) async throws -> ResolvedStream {
        // Asked now, but not waited for: the song starts without it (`ResolvedStream.lateTracking`).
        let tracking = auth == nil ? nil : Task { await playbackTracking(videoID) }
        do {
            var stream = try await resolveStream(videoID: videoID, opus: opus)
            if stream.tracking == nil { stream.lateTracking = tracking } else { tracking?.cancel() }
            return await withPlaylist(stream)
        } catch {
            tracking?.cancel()
            throw error
        }
    }

    /// Signed in, the History URLs for a song streamed anonymously: from the account's web player,
    /// asked as the song starts, as the site does. Asked only when the play is reported, YouTube
    /// drops the report: it says more was played than the time since the ask.
    func playbackTracking(_ videoID: String) async -> PlaybackTracking? {
        guard auth != nil else { return nil }
        return (try? await webPlayer(videoID)).flatMap(Self.tracking)
    }
}
