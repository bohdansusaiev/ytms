import SwiftUI
import YTMKit

@main
struct YTMSApp: App {
    @State private var player: Player
    @State private var account: Account
    @State private var downloads: Downloads
    @State private var sleepTimer: SleepTimer
    @State private var discordPresence: DiscordPresence
    @State private var updates: UpdateChecker
    @State private var queueSaver: QueueSaver?
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @AppStorage("menuBarExtra") private var showsMenuBarExtra = true
    @AppStorage("appearance") private var appearance = AppearanceMode.automatic
    @AppStorage("accent") private var accent = AccentChoice.standard
    @State private var hasLoaded = false

    /// ytms's own data (what was playing, Recently played); nil if it won't open, and they aren't kept.
    private let database = YTMSApp.openDatabase()
    /// The mini player was open at quit: it opens alone, in the main window's place. Read once, at launch.
    private static let opensMiniPlayer = UserDefaults.standard.bool(forKey: AppDelegate.miniPlayerOpenKey)

    private static func openDatabase() -> AppDatabase? {
        #if DEBUG
        E2E.start()
        #endif
        do { return try AppDatabase.open(AppDatabase.file) } catch {
            devLog("database: \(error)")
            return nil
        }
    }

    /// A downloaded song plays from its file, offline, and isn't reported to History.
    nonisolated private static func stream(_ videoID: String, downloads: Downloads) async throws -> ResolvedStream {
        if let local = await downloads.localStream(videoID) { return local }
        let stream = try await ytm.stream(videoID: videoID, opus: true)
        // Opus plays from OpusServer; where that won't start, AAC does.
        if stream.opusInitSegment != nil, await !OpusServer.shared.start() {
            return try await ytm.stream(videoID: videoID)
        }
        return stream
    }

    /// Plays reach the account's History unless Settings › General says not to.
    nonisolated private static func report(_ tracking: PlaybackTracking, played: TimeInterval) async {
        guard UserDefaults.standard.object(forKey: "reportHistory") as? Bool ?? true else { return }
        do {
            try await ytm.reportPlayback(tracking, played: played)
            await devLog("history: reported \(Int(played))s played")
        } catch {
            await devLog("history report failed: \(error.localizedDescription)")
        }
    }

    nonisolated private static func radio(_ from: Player.RadioFrom) async throws -> Player.RadioSongs {
        let page = switch from {
        case .song(let videoID): try await ytm.radio(videoID: videoID)
        case .more(let continuation): try await ytm.radio(continuation: continuation)
        }
        return Player.RadioSongs(items: page.tracks.map(QueueItem.init), more: page.continuation)
    }

    init() {
        let initialAccent = UserDefaults.standard.string(forKey: "accent").flatMap(AccentChoice.init) ?? .standard
        initialAccent.applyToAppKit()
        #if DEBUG
        HangWatch.shared.start()   // from the first moment, so a slow launch shows too
        #endif
        // Artwork comes through AsyncImage → URLSession.shared; give it room to stay cached.
        // On disk: in memory, `Covers` has them decoded.
        URLCache.shared = CoverCache.make()
        let downloads = Downloads()
        _downloads = State(initialValue: downloads)
        let player = Player(resolve: { try await YTMSApp.stream($0, downloads: downloads) },
                            radio: YTMSApp.radio, report: YTMSApp.report, musicEdge: MusicEdges.find)
        let account = Account()
        if let database {
            do {
                if let saved = try database.savedQueue() { player.restore(saved) }
            } catch {
                devLog("database: couldn't read the saved queue: \(error)")
            }
            player.recent.load(from: database)
            account.searches.load(from: database)
            account.forgetRecents = { accounts in
                for account in accounts { UserDefaults.standard.removeObject(forKey: "recentPlaylists." + account) }
                do { try database.forgetRecents(of: accounts) } catch { devLog("database: couldn't forget: \(error)") }
            }
            let saver = QueueSaver(player: player, database: database)
            saver.start()
            _queueSaver = State(initialValue: saver)
        }
        _player = State(initialValue: player)
        _account = State(initialValue: account)
        _sleepTimer = State(initialValue: SleepTimer(player: player))
        SongNotifications.watch(player)
        DockIcon.watch(player)
        DesktopWidgets.start(player: player, account: account)
        let discordPresence = DiscordPresence(player: player)
        discordPresence.start()
        _discordPresence = State(initialValue: discordPresence)
        let updates = UpdateChecker()
        updates.start()
        _updates = State(initialValue: updates)
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            RootView()
                .frame(minWidth: SidebarFitsWindow.minWindowWidth, minHeight: 600)
                .environment(player)
                .environment(account)
                .environment(downloads)
                .tint(accent.tint)
                // NSApp's appearance reaches every window (Settings, the mini player, the menu bar
                // item); preferredColorScheme would only reach this one.
                .onChange(of: appearance, initial: true) { NSApp.appearance = appearance.nsAppearance }
                .onAppear(perform: wireUp)
                .onChange(of: account.recentlyPlayedScope, initial: true, scopeRecentlyPlayed)
                .task { await load() }
                .alert("Couldn't Download", isPresented: $downloads.showsProblem, presenting: downloads.problem) { _ in
                    Button("OK", role: .cancel) {}
                } message: { Text($0) }
        }
        // The tall bar, by name: left to macOS 15, a window with no title gets the compact one, its buttons 7 pt
        // above ours (WindowChrome.topInset).
        .windowToolbarStyle(.unified)
        .defaultLaunchBehavior(Self.opensMiniPlayer ? .suppressed : .presented)
        .commands {
            PlayerCommands(player: player, account: account)
            SaveToPlaylistCommands(player: player, account: account)
            OpenLinkCommands()
            UpdateCommands(updates: updates)
        }
        // Its level and Spaces follow its ⋯ menu (MiniPlayerWindowStyle). Back at launch if it was open
        // at quit (AppDelegate); Window › Switch to Mini Player stands in for the menu item it would add.
        Window("Mini Player", id: MiniPlayer.id) {
            MiniPlayerView()
                .environment(player)
                .environment(account)
                .environment(downloads)   // SongMenu's, in its Up Next and Track Info
                .tint(accent.tint)
                .onAppear(perform: wireUp)
                .onChange(of: account.recentlyPlayedScope, initial: true, scopeRecentlyPlayed)
                .task { await load() }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .windowBackgroundDragBehavior(.enabled)
        .defaultPosition(.topTrailing)
        .defaultLaunchBehavior(Self.opensMiniPlayer ? .presented : .suppressed)
        .restorationBehavior(.disabled)
        .commandsRemoved()
        // Floating, like Tic's: it's waiting on an answer. Never restored or in the Window menu: it only
        // means something while there's an update or a check to show.
        Window("Software Update", id: UpdateWindow.id) {
            UpdateView().environment(updates).tint(accent.tint)
        }
        .windowLevel(.floating)
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .commandsRemoved()
        Settings {
            SettingsView().environment(player).environment(account).environment(updates).tint(accent.tint)
        }
        MenuBarExtra(isInserted: $showsMenuBarExtra) {
            MenuBarPlayer()
                .environment(player)
                .environment(account)
                .environment(sleepTimer)
                .environment(updates)
                .tint(accent.tint)
        } label: {
            MenuBarLabel(player: player, updates: updates)
        }
        .menuBarExtraStyle(.window)
    }

    /// Whichever window opens first (the main one, or the mini player on its own) hands the app's
    /// pieces to the Dock menu and the key monitor. Each step is safe to repeat.
    private func wireUp() {
        SpaceToPlay.install(player)
        appDelegate.player = player
        appDelegate.database = database
        appDelegate.account = account
        appDelegate.updates = updates
        appDelegate.openWindow = openWindow
        #if DEBUG
        DevHarness.start(player: player, account: account)
        #endif
    }

    /// Each account's own Recently played; signed in but not yet known, the last one's stays.
    private func scopeRecentlyPlayed(_: String?, _ scope: String?) {
        guard let scope else { return }
        player.recent.scope(to: scope)
        account.searches.scope(to: scope)
        account.saver.scope(to: scope)
    }

    /// Downloads, the account and its playlists, once per launch, from whichever window opens first.
    private func load() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        async let loadingDownloads: Void = downloads.load()   // offline, it's all there is to play
        await account.restore()
        await loadingDownloads
        if !player.isPlaying, let song = player.current { player.expect(song.videoID) }
        await downloads.refreshPlaylists()
        Task(priority: .utility) { await downloads.repairArtists() }
    }

}
