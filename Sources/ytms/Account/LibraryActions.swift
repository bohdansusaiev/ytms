import Foundation
import YTMKit

/// What people add to their library or take out of it, artists they subscribe to included: it shows at once, with the
/// banner and Undo (⌘Z), then goes to YouTube Music. If that says no, it goes back and the account's alert says why.
extension Account {
    /// Nil where there's nothing to add or take out: signed out, the library not loaded, the account's own playlist, a
    /// podcast, a music video (YouTube Music saves only its song), something only on this Mac.
    func isInLibrary(_ item: ShelfItem) -> Bool? {
        guard isSignedIn else { return nil }
        switch item {
        case .track(let track):
            let isSaved = library.savedIDs.contains(item.id)
            let canSave = !track.isVideo && track.isEpisode != true
            guard library.sections[.songs] != nil, isSaved || canSave else { return nil }
            return isSaved
        case .album(let album):
            guard album.browseID.hasPrefix("MPRE") else { return nil }
            return library.sections[.albums].map { _ in library.savedIDs.contains(item.id) }
        case .artist(let artist):
            guard !DownloadID.isLocal(artist.browseID) else { return nil }
            return library.sections[.subscriptions].map { _ in library.subscribedIDs.contains(artist.browseID) }
        case .playlist(let card):
            let saved = playlists.first { $0.browseID == card.browseID }
            let isOwn = saved?.isEditable ?? card.isEditable
            guard !isOwn, card.browseID.hasPrefix("VL"), card.browseID != "VLLM" else { return nil }
            return saved != nil
        case .button: return nil
        }
    }

    /// `was`: in or out before this, where a page knows better than the library. `channelID`: the one a subscription
    /// goes to, where the page knows it (an artist's page can have another ID). `place`: where it was, when Undo puts
    /// it back. An undo or redo (`quietly`) has no banner of its own. Answers whether it's in now: not `isIn` if
    /// YouTube Music said no.
    @discardableResult
    func setInLibrary(_ item: ShelfItem, _ isIn: Bool, was before: Bool? = nil, channelID: String? = nil,
                      at place: LibraryIndex.Place? = nil, quietly: Bool = false) -> Task<Bool, Never> {
        let owner = identity, mode = restrictedMode, previous = libraryEdits[item.id]?.task, id = UUID()
        let shown = before ?? isInLibrary(item) ?? !isIn
        let was = show(item, isIn, at: place)
        let item = was?.item ?? item   // the library's own, with its picture
        let change = quietly ? nil : PlaylistChange(library: item, isIn)
        saver.show(change)
        saver.undoManager?.registerUndo(withTarget: self) { account in
            guard account.identity == owner else { return }
            account.setInLibrary(item, !isIn, channelID: channelID, at: was, quietly: true)
        }
        saver.undoManager?.setActionName(Self.actionName(item, isIn))

        let edit = Task {
            // Undo pressed before the change itself got there. That may be refused, so it says what this goes back to.
            let before = await previous?.value ?? shown
            defer { if libraryEdits[item.id]?.id == id { libraryEdits[item.id] = nil } }
            guard identity == owner, restrictedMode == mode else { return before }
            do {
                try await send(item, isIn, channelID: channelID, as: owner)
                devLog("library: \(isIn ? "added" : "removed") \(item.logged)")
                return isIn
            } catch {
                guard identity == owner, restrictedMode == mode else { return before }
                // Not while a later change to it shows: that one goes back to here itself, if it has to.
                if libraryEdits[item.id]?.id == id { show(item, before, at: was) }
                if let change { saver.hide(change.id) }
                fail("library: \(isIn ? "add" : "remove") \(item.logged)", error)
                return before
            }
        }
        libraryEdits[item.id] = (id, edit)
        return edit
    }

    /// Once YouTube Music has answered every change under way: a list asked for before that may not have them.
    func libraryEditsDone() async {
        for edit in libraryEdits.values { _ = await edit.task.value }
    }

    private static func actionName(_ item: ShelfItem, _ isIn: Bool) -> String {
        if item.isArtist { return isIn ? String(localized: "Subscribe") : String(localized: "Unsubscribe") }
        return isIn ? String(localized: "Add to Library") : String(localized: "Remove from Library")
    }

    @discardableResult
    private func show(_ item: ShelfItem, _ isIn: Bool, at place: LibraryIndex.Place?) -> LibraryIndex.Place? {
        switch item {
        case .track: library.set(item, in: .songs, isIn, at: place)
        case .album: library.set(item, in: .albums, isIn, at: place)
        case .artist: library.set(item, in: .subscriptions, isIn, at: place)
        case .playlist(let card): list(card, isIn, at: place?.index ?? 0)
        case .button: nil
        }
    }

    private func send(_ item: ShelfItem, _ isIn: Bool, channelID: String?, as owner: Identity?) async throws {
        switch item {
        case .track(let track): try await ytm.setSongInLibrary(track.videoID, isIn)
        case .album(let album): try await ytm.setAlbumInLibrary(album.browseID, isIn)
        case .playlist(let card): try await ytm.setPlaylistInLibrary(card.browseID, isIn)
        case .artist(let artist):
            var channel = channelID
            if channel == nil {
                let page = try await ytm.artist(artist.browseID)
                guard identity == owner else { throw CancellationError() }
                channel = page.channelID
                // A name in a song's row has no picture: the library gets the page's.
                if artist.thumbnails.isEmpty, let place = library.set(item, in: .subscriptions, false) {
                    library.set(.artist(page.card(artist.browseID)), in: .subscriptions, true, at: place)
                }
            }
            guard let channel else { throw YTMError.badResponse("No subscription channel for this artist") }
            try await ytm.subscribe(channel, isIn)
        case .button: break
        }
    }
}

private extension ShelfItem {
    var logged: String {
        if case .track(let track) = self { loggedSong(track.title, track.videoID) } else { String(id.dropFirst()) }
    }
}
