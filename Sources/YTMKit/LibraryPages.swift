import Foundation

extension YTMClient {
    /// One of the account's library pages, in YouTube Music's order or in `sort` (one of its `sorts`).
    public func library(_ section: LibrarySection, sort: LibrarySort? = nil) async throws -> LibraryPage {
        guard auth != nil else { throw YTMError.signedOut }
        // A sort reloads the page through a continuation of its own, as music.youtube.com's menu does.
        // It isn't saved: the page opens in YouTube Music's order again next time.
        let body: [String: JSON] = if let sort {
            ["continuation": .string(sort.token)]
        } else {
            ["browseId": .string(section.rawValue)]
        }
        return Pages.library(try await call("browse", body))
    }

    /// More of a library page, from `LibraryPage.continuation`.
    public func library(continuation: String) async throws -> LibraryPage {
        Pages.library(try await call("browse", ["continuation": .string(continuation)]))
    }

    /// The account's playlists, every page of them, Liked Music (`VLLM`) among them, and the order they come in.
    public func playlists() async throws -> (cards: [PlaylistCard], sort: LibrarySort?) {
        let (items, sort) = try await wholeLibrary(.playlists)
        return (Pages.playlistCards(items), sort)
    }

    public func libraryItems(_ section: LibrarySection) async throws -> [ShelfItem] {
        try await wholeLibrary(section).items
    }

    /// Only publish complete sections. A failed continuation must not truncate the offline index.
    private func wholeLibrary(_ section: LibrarySection) async throws -> (items: [ShelfItem], sort: LibrarySort?) {
        guard auth != nil else { throw YTMError.signedOut }
        var body: [String: JSON] = ["browseId": .string(section.rawValue)]
        var seen = Set<String>()
        var items: [ShelfItem] = []
        var sort: LibrarySort?   // the first page's: the rest don't say
        while true {
            try Task.checkCancellation()
            let page = try Pages.checkedLibrary(try await call("browse", body), section: section)
            items += page.items
            sort = sort ?? page.sort
            guard let token = page.continuation else { return (items, sort) }
            guard seen.insert(token).inserted else { throw YTMError.badResponse("Repeated library page") }
            body = ["continuation": .string(token)]
        }
    }
}

/// The signed-in library: saved albums, the artists it has songs by, playlists.
extension Pages {
    /// A library page; the page re-sorted (a `sectionListContinuation`); or more of it (a grid's or a
    /// list's continuation). Albums and playlists come as a grid of cards, artists as a list of rows.
    /// Playlists' New playlist card opens no page, so it's skipped.
    static func library(_ v: JSON) -> LibraryPage {
        let envelope = libraryRows(v)
        return libraryPage(envelope)
    }

    /// Each playlist once: YouTube Music can list one on two pages, and a list showing it twice leaves a blank row.
    static func playlistCards(_ items: [ShelfItem]) -> [PlaylistCard] {
        items.compactMap { if case .playlist(let p) = $0 { p } else { nil } }.uniqued(by: \.browseID)
    }

    static func checkedLibrary(_ v: JSON, section: LibrarySection) throws -> LibraryPage {
        let hasEnvelope = !v["contents"]["singleColumnBrowseResultsRenderer"]["tabs"].array.isEmpty
            || !v["continuationContents"].isNull
            || !v["onResponseReceivedActions"].array.isEmpty
        guard hasEnvelope else {
            throw YTMError.badResponse("Missing library rows")
        }
        let page = libraryPage(libraryRows(v))
        let matched = page.items.filter { item in
            switch (section, item) {
            case (.songs, .track), (.subscriptions, .artist), (.artists, .artist),
                 (.albums, .album), (.playlists, .playlist): true
            default: false
            }
        }
        if !page.items.isEmpty && matched.isEmpty {
            throw YTMError.badResponse("Unexpected library items")
        }
        return LibraryPage(items: matched, sorts: page.sorts, sort: page.sort, continuation: page.continuation)
    }

    private struct LibraryEnvelope {
        let list: JSON
        let shelf: JSON
        let appended: [JSON]
    }

    private static func libraryRows(_ v: JSON) -> LibraryEnvelope {
        let more = v["continuationContents"]
        let tabs = v["contents"]["singleColumnBrowseResultsRenderer"]["tabs"].array
        let lists = [more["sectionListContinuation"]] + tabs.map {
            $0["tabRenderer"]["content"]["sectionListRenderer"]
        }
        for list in lists {
            for section in list["contents"].array {
                for block in [section] + section["itemSectionRenderer"]["contents"].array {
                    if !block["gridRenderer"].isNull {
                        return LibraryEnvelope(list: list, shelf: block["gridRenderer"], appended: [])
                    }
                    if !block["musicShelfRenderer"].isNull {
                        return LibraryEnvelope(list: list, shelf: block["musicShelfRenderer"], appended: [])
                    }
                }
            }
        }
        let appended = v["onResponseReceivedActions"].array.flatMap {
            $0["appendContinuationItemsAction"]["continuationItems"].array
        }
        let continuation = more["gridContinuation"].isNull ? more["musicShelfContinuation"] : more["gridContinuation"]
        return LibraryEnvelope(list: lists.first { !$0.isNull } ?? .null, shelf: continuation, appended: appended)
    }

    private static func libraryPage(_ envelope: LibraryEnvelope,
                                    item: (JSON) -> ShelfItem? = libraryItem) -> LibraryPage {
        let entries = envelope.shelf["items"].array + envelope.shelf["contents"].array + envelope.appended
        let items = entries.compactMap(item).uniqued(by: \.id)
        let button = envelope.list["header"]["musicSideAlignedItemRenderer"]["endItems"][0][
            "musicSortFilterButtonRenderer"
        ]
        let sorts = button["menu"]["musicMultiSelectMenuRenderer"]["options"].array.compactMap(sortOption)
        let current = text(button["title"])
        return LibraryPage(items: items, sorts: sorts, sort: sorts.first { $0.title == current },
                           continuation: nextToken(envelope.shelf) ?? itemToken(entries))
    }

    /// The page See all opens on an artist's Albums or Singles & EPs, or on a channel's (`id`) Videos, Playlists or
    /// Latest episodes; or more of it: a grid or a list, as the library's.
    /// Its albums say "Album • 2026", where the artist's page says only "2026": they read as there. Its episodes don't
    /// say whose they are: the channel's, which the page's head names.
    static func discography(_ v: JSON, of id: String? = nil) -> (items: [ShelfItem], continuation: String?) {
        let owner = text(v["header"]["musicHeaderRenderer"]["title"]).map { BrowseLink(name: $0, browseID: id) }
        let page = libraryPage(libraryRows(v)) { entry in
            guard let card = item(entry, labelled: false) else { return nil }
            if case .album(let album) = card, album.subtitle.hasPrefix("Album • ") { return libraryAlbum(card) }
            return owner.map { credited(card, to: $0) } ?? card
        }
        return (page.items, page.continuation)
    }

    /// A library card: an album as the Library shows it; a playlist editable when its menu offers
    /// Edit playlist (`playlistEditorEndpoint`), which YouTube Music puts only on the account's own.
    static func libraryItem(_ v: JSON) -> ShelfItem? {
        guard let card = item(v, labelled: false) else { return nil }
        guard case .playlist(var playlist) = card else { return libraryAlbum(card) }
        playlist.isEditable = v["musicTwoRowItemRenderer"]["menu"].first("playlistEditorEndpoint") != nil
        return .playlist(playlist)
    }

    /// A Sort by choice: its title, and the reload its command makes.
    static func sortOption(_ option: JSON) -> LibrarySort? {
        let r = option["musicMultiSelectMenuItemRenderer"]
        let commands = r["selectedCommand"]["commandExecutorCommand"]["commands"].array
        let token = commands.lazy.compactMap {
            $0["browseSectionListReloadEndpoint"]["continuation"]["reloadContinuationData"]["continuation"].string
        }.first
        guard let title = text(r["title"]), let token else { return nil }
        return LibrarySort(title: title, token: token)
    }

    /// An album as the Library shows it, without what it is: "Album • Queen • 1975" → "Queen · 1975".
    static func libraryAlbum(_ item: ShelfItem) -> ShelfItem {
        guard case .album(let a) = item else { return item }
        let subtitle = a.subtitle.components(separatedBy: " • ").dropFirst().joined(separator: " · ")
        return .album(AlbumCard(browseID: a.browseID, title: a.title, subtitle: subtitle, artists: a.artists,
                                thumbnails: a.thumbnails, isExplicit: a.isExplicit))
    }
}

extension Pages {
    /// Use only the library bookmark command, never a pin or history token on the same row.
    static func libraryToken(_ row: JSON, icons: Set<String>) -> String? {
        for entry in row["menu"]["menuRenderer"]["items"].array {
            let toggle = entry["toggleMenuServiceItemRenderer"]
            for state in ["default", "toggled"] {
                if let icon = toggle[state + "Icon"]["iconType"].string, icons.contains(icon) {
                    return toggle[state + "ServiceEndpoint"]["feedbackEndpoint"]["feedbackToken"].string
                }
            }
        }
        return nil
    }

    static func libraryRemovalToken(_ row: JSON) -> String? {
        libraryToken(row, icons: ["BOOKMARK", "LIBRARY_SAVED"])
    }

    static func libraryAddToken(_ row: JSON) -> String? {
        libraryToken(row, icons: ["BOOKMARK_BORDER", "LIBRARY_ADD"])
    }

    /// What adds the song to the library, or takes it out, in its watch page (`next`): from its own row, or the first
    /// one, which is the same song where YouTube Music plays its other version.
    static func songLibraryToken(_ response: JSON, videoID: String, add: Bool) -> String? {
        let tabbed = response["contents"]["singleColumnMusicWatchNextResultsRenderer"]["tabbedRenderer"]
        let tab = tabbed["watchNextTabbedResultsRenderer"]["tabs"][0]["tabRenderer"]
        let panel = tab["content"]["musicQueueRenderer"]["content"]["playlistPanelRenderer"]
        let rows = panel["contents"].array.map { entry in
            let wrapped = entry["playlistPanelVideoWrapperRenderer"]["primaryRenderer"]["playlistPanelVideoRenderer"]
            return wrapped == .null ? entry["playlistPanelVideoRenderer"] : wrapped
        }
        guard let row = rows.first(where: { $0["videoId"].string == videoID }) ?? rows.first else { return nil }
        return add ? libraryAddToken(row) : libraryRemovalToken(row)
    }

    static func albumPlaylistID(_ response: JSON) -> String? {
        let tab = response["contents"]["twoColumnBrowseResultsRenderer"]["tabs"][0]["tabRenderer"]
        let header = tab["content"]["sectionListRenderer"]["contents"][0]["musicResponsiveHeaderRenderer"]
        for button in header["buttons"].array {
            let play = button["musicPlayButtonRenderer"]["playNavigationEndpoint"]
            if let id = play["watchPlaylistEndpoint"]["playlistId"].string, id.hasPrefix("OLAK5uy_") {
                return id
            }
        }
        return nil
    }
}

extension YTMClient {
    /// Adds the song to the library or takes it out, with the command in its watch page: they go stale, so they're
    /// asked for each time.
    public func setSongInLibrary(_ videoID: String, _ isIn: Bool) async throws {
        guard let owner = auth as? YouTubeSession else { throw YTMError.signedOut }
        let response = try await call("next", ["videoId": .string(videoID), "isAudioOnly": true])
        guard auth as? YouTubeSession === owner else { throw CancellationError() }
        guard let token = Pages.songLibraryToken(response, videoID: videoID, add: isIn) else {
            throw YTMError.badResponse("No library command for this song")
        }
        let result = try await call("feedback", ["feedbackTokens": [.string(token)]])
        guard result["feedbackResponses"][0]["isProcessed"].bool == true else {
            throw YTMError.badResponse("The change to the library was not confirmed")
        }
    }

    public func setAlbumInLibrary(_ browseID: String, _ isIn: Bool) async throws {
        guard let owner = auth as? YouTubeSession else { throw YTMError.signedOut }
        let response = try await call("browse", ["browseId": .string(browseID)])
        guard auth as? YouTubeSession === owner else { throw CancellationError() }
        guard let id = Pages.albumPlaylistID(response) else {
            throw YTMError.badResponse("No library command for this album")
        }
        try await setPlaylistInLibrary(id, isIn)
    }

    public func setPlaylistInLibrary(_ browseID: String, _ isIn: Bool) async throws {
        guard auth != nil else { throw YTMError.signedOut }
        let id = String(browseID.trimmingPrefix("VL"))
        _ = try await call(isIn ? "like/like" : "like/removelike", ["target": ["playlistId": .string(id)]])
    }
}
