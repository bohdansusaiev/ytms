import CryptoKit
import SwiftUI
import YTMKit

/// The YouTube accounts signed in on this Mac, and the one requests go as. Each account's session (its cookies) is
/// its own Keychain item, and every change (Set-Cookie, rotation) is written back, so the saved copy never goes stale.
@MainActor @Observable
final class Account {
    /// Who's signed in, as `identity`: the account's own or one of its brand channels.
    private(set) var info: AccountInfo?
    /// Every Google account signed in on this Mac, in the order they were added.
    private(set) var accounts: [SavedAccount] = Account.stored([SavedAccount].self, "accounts") ?? [] {
        didSet {
            Self.store(accounts, "accounts")
            DiagnosticLog.shared.setSecrets(accounts.flatMap(\.secrets))
        }
    }
    /// Whom requests go as, and whose library the window shows; nil signed out.
    private(set) var identity: Identity? {
        didSet { Self.store(identity, "identity") }
    }
    var isSignedIn: Bool { identity != nil }
    /// The account `identity` is, or is a channel of.
    var current: SavedAccount? { accounts.first { $0.id == identity?.account } }
    var problem: String?
    /// The problem is a session that ended: its alert offers Sign In….
    private(set) var sessionEnded = false
    /// Liked Music, newest first; nil until it has loaded.
    private(set) var liked: [Track]?
    /// Which songs are liked, for every like button; changes at once, before YouTube answers.
    private(set) var likedIDs: Set<String> = []
    /// Songs explicitly disliked in this session, so menus offer Remove Dislike instead of Dislike.
    private(set) var dislikedIDs: Set<String> = []
    /// The last rating of each song still on its way to YouTube.
    @ObservationIgnored private var ratings: [String: UUID] = [:]
    /// The sidebar's playlists, as YouTube Music lists them; Liked Music aside (that's Liked Songs).
    private(set) var playlists: [PlaylistCard] = [] {
        didSet { library.replace(.playlists, with: playlists.map(ShelfItem.playlist), asOf: nil) }
    }
    private var changedPlaylists = ChangedPlaylists()
    /// The order YouTube Music lists them in, by its Sort menu's name; nil until they've loaded.
    private(set) var playlistOrder: String?
    let library = LibraryIndex()
    let pages = PageStore()
    /// How old the library index may be at launch before it's read again.
    private static let libraryAge: TimeInterval = 6 * 60 * 60
    /// Signing in, the library still on its way: the sidebar shimmers where the playlists go.
    private(set) var isLoadingLibrary = false
    /// `refreshPlaylists` is at it: the Playlists heading's arrow spins.
    private(set) var isRefreshingPlaylists = false
    /// Restricted Mode as requests carry it (Settings › Account): Home reloads on it, as on signing in.
    private(set) var restrictedMode = UserDefaults.standard.bool(forKey: "restrictedMode")

    @ObservationIgnored private var session: YouTubeSession?
    /// Switching to an account: a newer switch cancels it, so the old account's library never lands on the new one.
    @ObservationIgnored private var activation: Task<Void, Never>?

    @ObservationIgnored private var restored = false
    /// The saved session has been tried; until then, signed out may only mean "not yet".
    private(set) var hasRestored = false
    /// The search field's Recent, this account's.
    let searches = RecentSearches()
    /// Save to Playlist: its Recent, which playlists hold a song, the banner after a change.
    @ObservationIgnored private(set) lazy var saver = PlaylistSaver(account: self)
    /// The last change to each thing in the library, while it's on its way: the next one to it waits (`setInLibrary`).
    @ObservationIgnored var libraryEdits: [ShelfItem.ID: (id: UUID, task: Task<Bool, Never>)] = [:]

    /// Deletes what's kept on this Mac of what these accounts (`recentlyPlayedScope`) searched for and played.
    @ObservationIgnored var forgetRecents: ([String]) -> Void = { _ in }

    init() { DiagnosticLog.shared.setSecrets(accounts.flatMap(\.secrets)) }

    /// Signs back in as whoever was in use. Off the main thread: a Keychain read can wait on macOS's "allow access"
    /// dialog (every rebuild while ad-hoc signed), and the UI mustn't.
    func restore() async {
        guard !restored else { return }
        restored = true
        // The one session ytms kept before it took several accounts becomes the first.
        var first: String?
        if accounts.isEmpty, let cookies = try? await Self.cookies(for: SavedAccount(id: "").key) {
            accounts = [SavedAccount(id: "")]
            first = cookies
        }
        if let savedIdentity { await use(savedIdentity, cookies: first) }
        hasRestored = true
    }

    /// This build's own sessions only: the dev build signs in on its own. A copy of the released app's session
    /// ended within hours, most likely as the two apps each refreshed one Google session's cookies.
    @concurrent nonisolated private static func cookies(for key: String) async throws -> String? {
        try Keychain.string(for: key)
    }

    /// A new account, from the sign-in sheet: it's the one in use after it. Signing in again to an account that's
    /// already here replaces it.
    func signIn(cookies: String) async {
        let added = SavedAccount(id: UUID().uuidString)
        SavedSessions.shared.save(cookies, as: added.key)
        accounts.append(added)
        await use(Identity(account: added.id), cookies: cookies)
    }

    /// Requests go as `identity` from now on: the song plays on, and the library, likes and Home load as its.
    func use(_ identity: Identity, cookies: String? = nil) async {
        activation?.cancel()
        let switching = Task { await activate(identity, cookies: cookies) }
        activation = switching
        await switching.value
    }

    private func activate(_ identity: Identity, cookies given: String?) async {
        guard let saved = accounts.first(where: { $0.id == identity.account }) else { return }
        problem = nil
        var cookies = given
        if cookies == nil { cookies = await savedCookies(saved) }
        guard let cookies, !Task.isCancelled else { return }
        let key = saved.key
        let session = YouTubeSession(cookies: cookies, pageID: identity.pageID) {
            SavedSessions.shared.save($0, as: key)
        }
        self.session = session
        forgetLibrary()
        await ytm.setAuth(session)
        await session.startRotating()
        guard !Task.isCancelled else { return }   // a newer switch is under way: it sets whose identity this is
        self.identity = identity
        await library.restore(identity, restricted: restrictedMode)
        guard !Task.isCancelled else { return }
        isLoadingLibrary = true
        await showKept()
        guard !Task.isCancelled else { return }
        defer { if self.session === session { isLoadingLibrary = false } }
        do {
            // All at once: the playlists and likes needn't wait for the account's name.
            async let loadingPlaylists: Void = retrying("load playlists") { try await self.loadPlaylists() }
            async let loadingLiked: Void = retrying("load Liked Songs") { try await self.loadLiked() }
            let info = try await ytm.account()
            guard !Task.isCancelled else { return }
            self.info = info
            library.refresh(olderThan: Self.libraryAge)
            if identity.pageID == nil { remember(info, as: saved.id) }
            async let list = try? ytm.accountList()
            await loadingLiked
            await loadingPlaylists
            let listed = await list
            guard !Task.isCancelled, let index = accounts.firstIndex(where: { $0.id == saved.id }) else { return }
            if let listed {
                accounts[index].channels = listed.channels
                accounts[index].googleID = listed.accountID ?? accounts[index].googleID
            }
            forgetTwins(of: accounts[index])
        } catch YTMError.signedOut {
            if !Task.isCancelled { await ended(saved) }
        } catch {
            if !Task.isCancelled { problem = error.localizedDescription }
        }
    }

    /// The account's saved session. Nil when there's none, and the account has ended, or when it can't be read.
    private func savedCookies(_ saved: SavedAccount) async -> String? {
        do {
            if let cookies = try await Self.cookies(for: saved.key) { return cookies }
            await ended(saved)
        } catch {
            // Not that the session has ended: the account stays, to be picked again or tried at the next launch.
            if let refused = error as? Keychain.Refused { devLog("keychain: refused, \(refused.status)") }
            if !Task.isCancelled { fail("read the saved session", error) }
        }
        return nil
    }

    /// The account's own name, picture and Premium, for the menu while another is in use.
    private func remember(_ info: AccountInfo, as id: String) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        accounts[index].name = info.name
        accounts[index].handle = info.handle
        accounts[index].photo = info.photo
        accounts[index].isPremium = info.isPremium ?? accounts[index].isPremium
    }

    /// Another entry for the same Google account, signed in to again, goes with its session. The same account is the
    /// same Google ID, or the same channel handle; a name alone isn't, as two accounts can share one.
    private func forgetTwins(of saved: SavedAccount) {
        let twins = accounts.filter { other in
            other.id != saved.id && (saved.googleID != nil && other.googleID == saved.googleID
                || saved.handle != nil && other.handle == saved.handle)
        }
        for twin in twins {
            library.forget(account: twin.id)
            SavedSessions.shared.forget(twin.key)
        }
        accounts.removeAll { twins.contains($0) }
    }

    /// A session Google no longer knows: the account goes, and the alert says so and offers to sign in again.
    private func ended(_ saved: SavedAccount) async {
        await signOut(saved.id, forgetsRecents: false)   // it may be back in a minute
        problem = saved.name.isEmpty ? "Your YouTube session ended. Sign in again."
            : "Your YouTube session for \(saved.name) ended. Sign in again."
        sessionEnded = true
    }

    /// Restricted Mode on or off for every request from now on; Home reloads once the client has it.
    func setRestrictedMode(_ on: Bool) async {
        await ytm.setRestrictedMode(on)
        guard restrictedMode != on else { return }
        restrictedMode = on
        pages.forgetAll()
        guard let identity else { return }
        await library.restore(identity, restricted: on)
        guard self.identity == identity, restrictedMode == on else { return }
        library.refresh(olderThan: Self.libraryAge)
        try? await loadPlaylists()
    }

    /// Reads Liked Music again: on sign-in and whenever Liked Songs opens.
    func loadLiked() async throws {
        let tracks = try await ytm.likedSongs()
        try Task.checkCancellation()   // another account since
        library.keepLiked(tracks)
        show(liked: tracks)
    }

    private func show(liked tracks: [Track]) {
        if liked != tracks { liked = tracks }   // the same again draws nothing
        let ids = Set(tracks.map(\.videoID))
        if likedIDs != ids { likedIDs = ids }
    }

    /// The playlists and likes of the last time, until this launch's have come.
    private func showKept() async {
        let kept = (library.sections[.playlists] ?? []).compactMap {
            if case .playlist(let card) = $0 { card } else { nil }
        }
        if playlists.isEmpty, !kept.isEmpty { playlists = kept }
        let owner = session
        guard let tracks = await library.keptLiked(), session === owner, liked == nil else { return }
        show(liked: tracks)
    }

    private func retitle(_ browseID: String, _ title: String) {
        playlists = playlists.map { card in
            card.browseID != browseID ? card : PlaylistCard(browseID: card.browseID, title: title,
                                                            subtitle: card.subtitle, thumbnails: card.thumbnails,
                                                            isEditable: card.isEditable)
        }
    }

    /// Renames one of the account's playlists: the sidebar and its page show the new name at once, and the old one
    /// again if YouTube Music says no.
    @discardableResult
    func renamePlaylist(_ browseID: String, to title: String) async -> Bool {
        let owner = session
        let old = playlists.first { $0.browseID == browseID }?.title
        retitle(browseID, title)
        do {
            try await ytm.editPlaylist(browseID, title: title)
            devLog("renamed \(browseID)")
            return true
        } catch {
            guard session === owner else { return false }
            // Only its name: the list may have changed meanwhile.
            if let old, playlists.first(where: { $0.browseID == browseID })?.title == title { retitle(browseID, old) }
            fail("rename \(browseID)", error)
            return false
        }
    }

    /// A playlist YouTube Music no longer has (deleted elsewhere): out of the sidebar.
    func forgetPlaylist(_ browseID: String) {
        playlists.removeAll { $0.browseID == browseID }
    }

    /// Someone else's playlist, saved here or no longer: in the sidebar, or out of it. Out, it returns its place.
    func list(_ playlist: PlaylistCard, _ isIn: Bool, at index: Int) -> LibraryIndex.Place? {
        let was = playlists.firstIndex { $0.browseID == playlist.browseID }
        if let was, !isIn {
            return LibraryIndex.Place(item: .playlist(playlists.remove(at: was)), index: was)
        }
        if was == nil, isIn { playlists.insert(playlist, at: min(index, playlists.count)) }
        return nil
    }

    /// Deletes one of the account's playlists, on YouTube Music too: it leaves the sidebar once YouTube Music says
    /// it's gone.
    func deletePlaylist(_ browseID: String) async -> Bool {
        do {
            let owner = session
            try await ytm.deletePlaylist(browseID)
            guard session === owner else { return true }
            playlists.removeAll { $0.browseID == browseID }
            devLog("deleted \(browseID)")
            return true
        } catch {
            fail("delete \(browseID)", error)
            return false
        }
    }

    /// Makes a playlist, with songs in it or empty, then reads the playlists again so the sidebar lists it
    /// (first, while YouTube Music doesn't list it yet). Nil, and the alert says why, if YouTube says no.
    func createPlaylist(title: String, description: String, privacy: PlaylistPrivacy,
                        videoIDs: [String] = []) async -> PlaylistCard? {
        do {
            let owner = session
            let id = try await ytm.createPlaylist(title: title, description: description, privacy: privacy,
                                                  videoIDs: videoIDs)
            devLog("created playlist \(id) with \(videoIDs.count) songs")
            guard session === owner else { return nil }
            changedPlaylists.changed("VL" + id)
            try? await loadPlaylists()
            guard session === owner else { return nil }
            if let listed = playlists.first(where: { $0.browseID == "VL" + id }) { return listed }
            let made = PlaylistCard(browseID: "VL" + id, title: title, subtitle: "", thumbnails: [], isEditable: true)
            playlists.insert(made, at: 0)
            return made
        } catch {
            fail("new playlist with \(videoIDs.count) songs", error)
            return nil
        }
    }
}

// MARK: - Rating songs

extension Account {
    /// Likes or unlikes a song: the button changes at once, and changes back if YouTube says no.
    func setLiked(_ isLiked: Bool, videoID: String) async {
        await rate(videoID, isLiked ? .like : .indifferent)
    }

    /// Likes, unlikes or dislikes a song. Rating controls change at once, and revert if YouTube says no.
    /// Only this song's: others may be rated meanwhile, and another account come into use.
    func rate(_ videoID: String, _ rating: Rating, send: @Sendable (String, Rating) async throws -> Void = {
        try await ytm.rate($0, $1)
    }) async {
        let owner = session, change = UUID()
        let wasLiked = likedIDs.contains(videoID), wasDisliked = dislikedIDs.contains(videoID)
        ratings[videoID] = change
        defer { if ratings[videoID] == change { ratings[videoID] = nil } }
        switch rating {
        case .like:
            likedIDs.insert(videoID)
            dislikedIDs.remove(videoID)
        case .dislike:
            dislikedIDs.insert(videoID)
            likedIDs.remove(videoID)
        case .indifferent:
            likedIDs.remove(videoID)
            dislikedIDs.remove(videoID)
        }
        do {
            try await send(videoID, rating)
            guard session === owner else { return }
            if rating != .like { liked?.removeAll { $0.videoID == videoID } }
        } catch {
            guard session === owner else { return }
            if ratings[videoID] == change {   // not rated again since
                if wasLiked { likedIDs.insert(videoID) } else { likedIDs.remove(videoID) }
                if wasDisliked { dislikedIDs.insert(videoID) } else { dislikedIDs.remove(videoID) }
            }
            fail("\(rating.rawValue) \(videoID)", error)
        }
    }
}

extension Account {
    /// Reads the account's playlists, every page: on sign-in and on Refresh.
    func loadPlaylists() async throws {
        let owner = session
        let mode = restrictedMode
        let (cards, sort) = try await ytm.playlists()
        try Task.checkCancellation()   // another account since
        guard session === owner, restrictedMode == mode else { throw CancellationError() }
        playlistOrder = sort?.title
        changedPlaylists.listedByChange = playlistOrder == "Recently saved"
        let lists = cards.filter { $0.browseID != "VLLM" }
        saver.listed(lists, after: playlists)
        playlists = changedPlaylists.first(in: lists)
        devLog("read \(playlists.count) playlists")
    }

    /// The sidebar's Refresh, for changes made on a phone or the web. The playlists stay listed meanwhile.
    func refreshPlaylists() async {
        guard !isRefreshingPlaylists else { return }
        isRefreshingPlaylists = true
        defer { isRefreshingPlaylists = false }
        let owner = session
        do {
            try await loadPlaylists()
        } catch {
            if session === owner, !(error is CancellationError) { fail("refresh playlists", error) }
        }
    }

    /// Songs went in or out of one of the account's playlists: it goes to the top of the sidebar, as it does on
    /// YouTube Music.
    func songsChanged(in browseID: String) {
        changedPlaylists.changed(browseID)
        let lists = changedPlaylists.first(in: playlists)
        if lists != playlists { playlists = lists }
    }

    /// Whom `restore` signs back in as.
    private var savedIdentity: Identity? {
        if let saved = Self.stored(Identity.self, "identity"), accounts.contains(where: { $0.id == saved.account }) {
            return saved
        }
        return accounts.first.map { Identity(account: $0.id) }
    }

    /// Signed in when ytms was last open, and not back in yet: nobody's signed out.
    var isSigningBackIn: Bool { !hasRestored && !isSignedIn && savedIdentity != nil }

    /// Whose Home shows. While ytms signs back in at launch, already the account's: its last feed, not a signed-out
    /// one for the moment that takes.
    var homeOwner: HomeFeed.Owner {
        HomeFeed.Owner(identity: identity ?? (hasRestored ? nil : savedIdentity), restricted: restrictedMode)
    }

    /// A change YouTube didn't make: in the log, and in the account's alert.
    func fail(_ what: String, _ error: any Error) {
        devLog("\(what) failed: \(error.localizedDescription)")
        problem = error.localizedDescription
    }

    /// Whose Recently played shows: a hash of the account's handle (or name), so the database doesn't hold
    /// it; "" signed out; nil until that's known (at launch, or signed in but the account not loaded).
    var recentlyPlayedScope: String? {
        guard isSignedIn else { return hasRestored ? "" : nil }
        return info.map { Self.scope(of: $0.handle ?? $0.name) }
    }

    private static func scope(of who: String) -> String {
        SHA256.hash(data: Data(who.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// An account's own and its channels'.
    private func scopes(of saved: SavedAccount) -> [String] {
        let names = [saved.handle ?? saved.name] + saved.channels.map { $0.handle ?? $0.name }
        return names.filter { !$0.isEmpty }.map(Self.scope)
    }

    /// Signs out of the account in use.
    func signOut() async {
        if let id = identity?.account { await signOut(id) }
    }

    /// Forgets an account and its session on this Mac. The one in use: the next one is, or none and ytms is signed
    /// out. What it searched for and played goes too, unless its session only ended.
    func signOut(_ id: String, forgetsRecents: Bool = true) async {
        guard let gone = accounts.first(where: { $0.id == id }) else { return }
        library.forget(account: id)
        SavedSessions.shared.forget(gone.key)
        if forgetsRecents { forgetRecents(scopes(of: gone)) }
        accounts.removeAll { $0.id == id }
        guard identity?.account == id else { return }
        if let next = accounts.first { return await use(Identity(account: next.id)) }
        activation?.cancel()
        session = nil
        identity = nil
        forgetLibrary()
        await ytm.setAuth(nil)
    }

    /// The account and library shown, before another's load.
    private func forgetLibrary() {
        library.reset()
        pages.forgetAll()
        libraryEdits = [:]
        info = nil
        liked = nil
        likedIDs = []
        dislikedIDs = []
        ratings = [:]
        playlists = []
        saver.forget()
    }

    nonisolated private static func stored<Value: Decodable>(_: Value.Type, _ key: String) -> Value? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    nonisolated private static func store(_ value: some Encodable, _ key: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
    }

    /// For `.alert(isPresented:)`: dismissing the alert clears the problem.
    var showsProblem: Bool {
        get { problem != nil }
        set {
            if !newValue {
                problem = nil
                sessionEnded = false
            }
        }
    }
}

extension Account {
    /// A library read at sign-in, tried again after `pause` and twice that: YouTube Music now and then answers one
    /// with a 500, and nothing reads the playlists again this launch. Then the alert says why the sidebar is empty.
    func retrying(_ what: String, pause: Duration = .seconds(2), _ read: () async throws -> Void) async {
        for attempt in 1...3 {
            do {
                return try await read()
            } catch {
                if Task.isCancelled { return }
                if attempt == 3 { return fail(what, error) }
                devLog("\(what) failed, trying again: \(error.localizedDescription)")
                try? await Task.sleep(for: pause * attempt)
            }
        }
    }
}
