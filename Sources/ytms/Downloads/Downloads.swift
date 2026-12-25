import Foundation
import Observation
import YTMKit

/// Library › Downloads: songs, albums and playlists kept on this Mac to play without a connection.
/// The index (Application Support/ytms/downloads.json) says what's where. Two songs download at a
/// time; a removed download's files go to the Trash, never straight out.
@MainActor @Observable
final class Downloads {
    private(set) var index = DownloadIndex() { didSet { save() } }
    /// Songs queued (0) or downloading, by video id: the share fetched.
    private(set) var progress: [String: Double] = [:]
    /// Why the last download failed, for an alert.
    var problem: String?

    /// For `.alert(isPresented:)`: dismissing the alert clears the problem.
    var showsProblem: Bool {
        get { problem != nil }
        set { if !newValue { problem = nil } }
    }

    static let defaultFolder = URL.musicDirectory.appending(path: "ytms", directoryHint: .isDirectory)
    private static let limit = 2
    private let indexURL: URL
    typealias Fetch = @Sendable (SongDownload, @escaping @Sendable (Double) -> Void) async throws -> DownloadedSong
    /// Both injected by tests: the app asks YouTube, and saves where Settings says.
    private let fetch: Fetch
    private let givenFolder: URL?
    /// Index writes, in order, off the main thread.
    nonisolated static let saving = DispatchQueue(label: "ytms.downloads", qos: .utility)

    @ObservationIgnored private var queue: [String] = []
    @ObservationIgnored private var running: [String: Task<Void, Never>] = [:]
    /// Songs someone asked for since launch: only these say so when they fail.
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var refreshed = false

    init(indexURL: URL = URL.applicationSupportDirectory.appending(path: "ytms/downloads.json"), folder: URL? = nil,
         fetch: @escaping Fetch = { try await $0.run(client: ytm, progress: $1) }) {
        self.indexURL = indexURL
        givenFolder = folder
        self.fetch = fetch
    }

    // MARK: - What's here

    /// Downloaded or on its way. Not one that failed and waits to be tried again: it can be asked for.
    func contains(_ videoID: String) -> Bool { isDownloaded(videoID) || progress[videoID] != nil }

    /// On disk and ready to play offline.
    func isDownloaded(_ videoID: String) -> Bool { index.songs[videoID]?.file != nil }

    /// All of it downloaded, or some of it on its way.
    func contains(item id: String) -> Bool {
        guard let item = index.items.first(where: { $0.id == id }) else { return false }
        return progress(of: item) != nil || item.videoIDs.allSatisfy(isDownloaded)
    }

    /// Bytes on disk.
    func size(of item: DownloadItem) -> Int64 {
        item.videoIDs.reduce(0) { $0 + (index.songs[$1]?.size ?? 0) }
    }

    /// The share downloaded, while any of the item's songs are queued or downloading; nil otherwise.
    func progress(of item: DownloadItem) -> Double? {
        guard item.videoIDs.contains(where: { progress[$0] != nil }) else { return nil }
        let shares = item.videoIDs.map { progress[$0] ?? (index.songs[$0]?.file == nil ? 0 : 1) }
        return shares.reduce(0, +) / Double(shares.count)
    }

    /// Items that currently have at least one song queued or downloading.
    var activeItems: [DownloadItem] {
        index.items.filter { progress(of: $0) != nil }
    }

    /// Overall share (0...1) across all currently active downloads; nil when idle.
    var overallProgress: Double? {
        let active = activeItems
        guard !active.isEmpty else { return nil }
        let ids = Self.unique(active.flatMap(\.videoIDs))
        guard !ids.isEmpty else { return nil }
        let sum = ids.reduce(0.0) { total, id in
            total + (progress[id] ?? (index.songs[id]?.file == nil ? 0 : 1))
        }
        return sum / Double(ids.count)
    }

    /// The item's songs, in order, to play.
    func queueItems(_ item: DownloadItem) -> [QueueItem] {
        item.videoIDs.compactMap { index.songs[$0] }.map { song in
            QueueItem(videoID: song.videoID, title: song.title, artist: song.artist,
                      albumID: item.kind == .album ? item.id : nil, artworkURL: song.artworkURL,
                      duration: song.duration)
        }
    }

    func files(_ item: DownloadItem) -> [URL] { item.videoIDs.compactMap { index.songs[$0]?.file } }

    /// A downloaded song's file, to play offline. One deleted in Finder is forgotten; one on a drive that's away isn't,
    /// and streams meanwhile.
    func localStream(_ videoID: String) -> ResolvedStream? {
        guard let song = index.songs[videoID], let file = song.file else { return nil }
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else {
            if DownloadIndex.isGone(file) { index.removeSong(videoID) }
            return nil
        }
        return .local(file, duration: song.duration, loudnessDb: song.loudnessDb)
    }

    // MARK: - Downloading

    /// A song on its own: a row of its own.
    func download(_ track: Track) {
        download(DownloadItem(id: track.videoID, kind: .song, title: track.title,
                              subtitle: track.artists.map(\.name).joined(separator: ", "),
                              artworkURL: track.thumbnails.url(atLeast: 120), videoIDs: []), tracks: [track])
    }

    /// An album or a playlist, whole: one row listing `tracks`, the ones not here yet queued. One that's listed
    /// already keeps its songs, and tries those that failed again.
    func download(_ item: DownloadItem, tracks: [Track]) {
        if let listed = index.items.first(where: { $0.id == item.id }) {
            asked.formUnion(listed.videoIDs)
            enqueue(listed.videoIDs)
        } else {
            var item = item
            item.videoIDs = Self.unique(tracks.map(\.videoID))
            index.items.insert(item, at: 0)
            asked.formUnion(item.videoIDs)
            enqueue(tracks)
        }
    }

    private func enqueue(_ tracks: [Track]) {
        var songs = index.songs
        for track in tracks where songs[track.videoID] == nil { songs[track.videoID] = DownloadedSong(track) }
        index.songs = songs
        enqueue(tracks.map(\.videoID))
    }

    /// Queues those of the index's songs that aren't here or on their way.
    private func enqueue(_ ids: [String]) {
        let missing = Self.unique(ids).filter { !contains($0) }
        queue += missing
        progress.merge(missing.map { ($0, 0) }) { old, _ in old }
        pump()
    }

    /// Starts queued songs while fewer than two are downloading.
    private func pump() {
        while running.count < Self.limit, !queue.isEmpty {
            let id = queue.removeFirst()
            guard let song = index.songs[id], song.file == nil else {
                progress[id] = nil
                continue
            }
            let job = SongDownload(song: song, albumArtist: albumArtist(of: song), folder: folder, lyrics: savesLyrics)
            running[id] = Task {
                do {
                    try await SongDownload.check(job.folder)
                } catch {   // the rest would be fetched for nothing too
                    guard !Task.isCancelled else { return }
                    for id in self.queue { self.progress[id] = nil }
                    self.queue = []
                    return self.failed(id, error)
                }
                let began = Date.now
                do {
                    let done = try await self.fetch(job) { share in
                        Task { @MainActor in self.advance(id, to: share) }
                    }
                    let took = Date.now.timeIntervalSince(began)
                    devLog(String(format: "downloaded %@ in %.1fs, ", loggedSong(song.title, id), took)
                           + (done.size ?? 0).formatted(.byteCount(style: .file)))
                    self.finished(done)
                } catch {
                    // Removed: by now it may have been asked for again, and that one goes on.
                    if !Task.isCancelled { self.failed(id, error) }
                }
            }
        }
    }

    private func advance(_ id: String, to share: Double) {
        guard let old = progress[id] else { return }   // done, failed or removed meanwhile
        progress[id] = max(old, share)
    }

    private func finished(_ song: DownloadedSong) {
        running[song.videoID] = nil
        progress[song.videoID] = nil
        if index.songs[song.videoID] != nil {
            index.songs[song.videoID] = song
        } else if let file = song.file {
            Self.trash([file])   // removed while it downloaded
        }
        pump()
    }

    private func failed(_ id: String, _ error: any Error) {
        running[id] = nil
        progress[id] = nil
        defer { pump() }
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
        devLog("download of \(loggedSong(index.songs[id]?.title, id)) failed: \(Self.logged(error))")
        if asked.remove(id) != nil, problem == nil, let song = index.songs[id] {
            problem = "“\(song.title)” couldn't download. \(error.localizedDescription)"
        }
        // Mostly it passes (offline, a server error, a full disk): it stays listed, and is tried again when it's asked
        // for, or at the next launch.
        if Self.isFinal(error) { index.removeSong(id) }
    }

    // MARK: - Removing

    /// A row: its songs go to the Trash, but for those another row holds too.
    func remove(_ item: DownloadItem) {
        // The songs the row here lists: a page's own item for it lists none.
        let songs = index.items.first { $0.id == item.id }?.videoIDs ?? []
        index.items.removeAll { $0.id == item.id }
        let held = Set(index.items.flatMap(\.videoIDs))
        discard(songs.filter { !held.contains($0) })
    }

    /// Remove the standalone row first. Without one, remove the song from every collection.
    func remove(videoID: String) {
        if index.items.contains(where: { $0.id == videoID && $0.kind == .song }) {
            index.items.removeAll { $0.id == videoID && $0.kind == .song }
            if index.items.contains(where: { $0.videoIDs.contains(videoID) }) { return }
        }
        discard([videoID])
    }

    func removeAll() {
        for task in running.values { task.cancel() }
        running = [:]
        queue = []
        progress = [:]
        Self.trash(index.songs.values.compactMap(\.file))
        index = DownloadIndex()
    }

    private func discard(_ ids: [String]) {
        var index = self.index, files: [URL] = []
        for id in ids {
            running.removeValue(forKey: id)?.cancel()
            queue.removeAll { $0 == id }
            progress[id] = nil
            if let file = index.songs[id]?.file { files.append(file) }
            index.removeSong(id)
        }
        self.index = index
        Self.trash(files)
        pump()
    }

    /// Moved to the Trash, off the main thread; never deleted outright.
    nonisolated private static func trash(_ files: [URL]) {
        guard !files.isEmpty else { return }
        Task.detached(priority: .utility) {
            for file in files { try? FileManager.default.trashItem(at: file, resultingItemURL: nil) }
        }
    }

    // MARK: - Launch

    /// Reads the index, forgetting files deleted in Finder. Once, at launch.
    func load() async {
        guard !loaded else { return }
        loaded = true
        index = await Self.readIndex(from: indexURL)
    }

    /// Carries on with whatever was still downloading when ytms quit, or had failed. Once, at launch, after signing in:
    /// before, a Premium song is refused, and given up.
    func resume() { enqueue(index.items.flatMap(\.videoIDs)) }

    @concurrent nonisolated private static func readIndex(from indexURL: URL) async -> DownloadIndex {
        var index = DownloadIndex.read(from: indexURL)
        index.dropMissingFiles()
        return index
    }

    /// Settings › Downloads › Keep downloaded playlists up to date: songs added to a downloaded
    /// playlist since download too. Once, at launch, after signing in (for private playlists).
    func refreshPlaylists() async {
        guard !refreshed, UserDefaults.standard.object(forKey: "keepPlaylistsDownloaded") as? Bool ?? true else {
            return
        }
        refreshed = true
        for item in index.items where item.kind == .playlist {
            guard let tracks = try? await Self.tracks(of: item.id),
                  let at = index.items.firstIndex(where: { $0.id == item.id }) else { continue }
            let had = Set(index.items[at].videoIDs)
            let added = tracks.filter { !had.contains($0.videoID) }
            guard !added.isEmpty else { continue }
            index.items[at].videoIDs = Self.unique(index.items[at].videoIDs + added.map(\.videoID))
            enqueue(added)
            devLog("downloads: \(added.count) new in \(item.id)")   // its ID, not its name
        }
    }

    /// An album's or a playlist's songs, every page, as its page loads them.
    private static func tracks(of browseID: String) async throws -> [Track] {
        let first = try await ytm.collection(browseID)
        var tracks = first.tracks, token = first.continuation
        for _ in 0..<50 {
            guard let next = token else { break }
            let more = try await ytm.collection(continuation: next)
            tracks += more.tracks
            token = more.continuation
        }
        return tracks
    }

    // MARK: - Settings › Downloads

    private var folder: URL {
        givenFolder ?? UserDefaults.standard.string(forKey: "downloadFolder")
            .map { URL(filePath: $0, directoryHint: .isDirectory) } ?? Self.defaultFolder
    }

    private var savesLyrics: Bool { UserDefaults.standard.object(forKey: "downloadLyrics") as? Bool ?? true }

    /// An album's songs are filed under the album's artist, so they stay together.
    private func albumArtist(of song: DownloadedSong) -> String {
        let album = index.items.first { $0.kind == .album && $0.videoIDs.contains(song.videoID) }
        return album.map(\.subtitle).flatMap { $0.isEmpty ? nil : $0 } ?? song.artist
    }

    private func save() {
        let index = self.index, url = indexURL
        Self.saving.async { try? index.write(to: url) }
    }

    private static func unique(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }
    }
}

// What a failure means.
extension Downloads {
    /// Whether YouTube won't ever give the song, so there's no use in asking again.
    nonisolated static func isFinal(_ error: any Error) -> Bool {
        (error as? YTMError)?.isFinal ?? (error as? DownloadError == .streamOnly)
    }

    /// An error in a log line. The system's by number: a file's names its path, so the drive, the artist, the album.
    nonisolated static func logged(_ error: any Error) -> String {
        if error is YTMError || error is DownloadError { return "\(error)" }
        let error = error as NSError
        return ([error] + error.underlyingErrors.map { $0 as NSError }).map { "\($0.domain) \($0.code)" }
            .joined(separator: ", ")
    }
}

// Songs saved by ytms 0.0.11 or older.
extension Downloads {
    /// Asks who songs saved with a wrong artist are by: once, a request for each row that has some. Their files keep
    /// the names they have. Only the names found are set on the main thread.
    func repairArtists() async {
        let rows = await Self.wrongArtists(in: index)
        guard !rows.isEmpty else { return }
        devLog("downloads: wrong artists, rows to repair: \(rows.count)")
        var repaired = 0, failed = 0
        for row in rows where row.songs.contains(where: { index.songs[$0]?.hasWrongArtist == true }) {
            guard let artists = await Self.artists(of: row.songs, in: row.item) else {
                failed += 1
                continue
            }
            if !artists.isEmpty { index.setArtists(artists) }
            repaired += artists.count
        }
        devLog("downloads: wrong artists, songs repaired: \(repaired), rows failed: \(failed)")
    }

    @concurrent nonisolated private static func wrongArtists(
        in index: DownloadIndex
    ) async -> [(item: DownloadItem, songs: Set<String>)] {
        index.wrongArtists
    }

    /// Who `songs` of a row are by; nil when YouTube Music can't be asked.
    @concurrent nonisolated private static func artists(of songs: Set<String>,
                                                        in item: DownloadItem) async -> [String: [BrowseLink]]? {
        let tracks = item.kind == .song ? try? await ytm.radio(videoID: item.id).tracks   // the song itself first
            : try? await tracks(of: item.id)
        return tracks.map { tracks in
            Dictionary(tracks.filter { songs.contains($0.videoID) && !$0.artists.isEmpty }
                .map { ($0.videoID, $0.artists) }, uniquingKeysWith: { first, _ in first })
        }
    }
}
