import AVFoundation
import Observation
import YTMKit

// One file, past file_length: the queue and the decks are private(set) to it, and the code that moves them
// stays where it can.
// swiftlint:disable file_length

/// Plays the queue on two decks: one plays, the other holds the next song ready. That gives
/// instant skips, crossfades, and gapless albums (the ready deck starts the moment the other ends).
@MainActor @Observable
final class Player {
    typealias Resolver = @Sendable (String) async throws -> ResolvedStream
    /// Smart crossfade: seconds into a stream where its music ends (`atEnd`) or starts, if it can tell.
    typealias MusicEdge = @Sendable (ResolvedStream, _ atEnd: Bool) async -> Double?
    /// Songs like a video id, it first (its radio), or that radio's next page.
    typealias Radio = @Sendable (RadioFrom) async throws -> RadioSongs
    /// Tells YouTube a song played (its stats URLs, the seconds heard), for the account's History.
    typealias Report = @Sendable (PlaybackTracking, TimeInterval) async -> Void

    /// A crossfade in progress. `to` is the queue index fading in.
    struct Fade: Equatable {
        let to: Int
        let length: Double
        let fromDeck: Int
        let toDeck: Int
        /// The song before comes to its end, rather than being skipped.
        let isNatural: Bool
    }

    @ObservationIgnored let nowPlayingQueue = NowPlayingQueue(center: .default())
    private(set) var queue: [QueueItem] = []
    private(set) var index: Int?
    private(set) var isPlaying = false
    /// Said ten times a second while ytms can be seen, else once: every view that shows it would be drawn again, for
    /// nobody. Read, it's always right.
    private(set) var position: Double {
        get {
            access(keyPath: \.position)
            return clock
        }
        set {
            withMutation(keyPath: \.position) { clock = newValue }
            shownClock = newValue
        }
    }
    @ObservationIgnored private var clock = 0.0
    @ObservationIgnored private var shownClock = 0.0
    @ObservationIgnored var isSeen: () -> Bool = { WindowsInView.any }
    /// Each deck's seeks not yet done: until they are, its clock still tells the old time, which would pull the
    /// playhead back from where it was let go, then forward again. They go with the deck's player (`install`):
    /// one let go of mid-seek may never say it's done, and the clock would be ignored from then on.
    @ObservationIgnored private var seeking = [0, 0]
    private(set) var duration: Double = 0
    /// The song playing is a live stream: it has no length and nothing to seek to.
    private(set) var isLive = false {
        didSet { if isLive != oldValue { publishNowPlaying() } }   // known once the stream resolves
    }
    private(set) var fade: Fade?
    /// A backward skip may still be resolving its stream before the fade starts.
    private(set) var resolvingPrevious: QueueItem?
    private(set) var lastError: String?
    /// What the queue was played from ("Liked Songs", a shelf's title), for "Playing from …".
    private(set) var source: String?
    /// What was played from lately (Home's Recently played).
    let recent = RecentlyPlayed()
    /// `CrossfadeSettings.isOffered`; tests of the fades turn it on.
    @ObservationIgnored var offersCrossfade = CrossfadeSettings.isOffered
    var settings = CrossfadeSettings.saved { didSet { settings.save() } }
    var sound = SoundSettings.saved { didSet { sound.save(); applySound() } }
    var repeats = Repeat.off {
        didSet {
            if repeats == .one, let fade, fade.isNatural, active == fade.fromDeck {
                leaveFade()   // it was ending: it's the one to repeat
            } else if index == queue.count - 1 {
                prepareNext()   // on the last song it changes what's next
            }
        }
    }
    /// Shuffle reorders what's after the current song; turning it off puts the original order back.
    var isShuffled = false { didSet { if isShuffled != oldValue { reshuffle() } } }
    var volume: Float = 1 { didSet { applyGains() } }
    /// Similar music when the queue ends: near its end, songs like its last one join it.
    var autoplay = UserDefaults.standard.object(forKey: "autoplay") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(autoplay, forKey: "autoplay")
            if autoplay { topUp() } else { dropAutoplay() }
        }
    }

    var current: QueueItem? { index.map { queue[$0] } }
    var upNext: QueueItem? { nextIndex().map { queue[$0] } }

    @ObservationIgnored private let resolve: Resolver
    @ObservationIgnored private let musicEdge: MusicEdge?
    @ObservationIgnored private let radio: Radio?
    @ObservationIgnored private let report: Report?
    /// Each deck's song's stats URLs, and whether this play of it has been reported.
    @ObservationIgnored private var tracking: [PlaybackTracking?] = [nil, nil]
    @ObservationIgnored private var reported = [false, false]
    /// Autoplay fetching more songs, and what it fetched them from (so it asks once for each).
    @ObservationIgnored private var toppingUp: Task<Void, Never>?
    @ObservationIgnored private var toppedUpFrom: RadioFrom?
    /// The next page of the radio Autoplay is on, so it goes on rather than starting a new one each time.
    @ObservationIgnored private var station: String?
    /// The queue ran out while Autoplay was still fetching: play on when its songs arrive.
    @ObservationIgnored private var resumeAfterTopUp = false
    /// The two players. Emptying one swaps in a new one (`clear(deck:)`), so don't hold on to them.
    @ObservationIgnored private(set) var decks: [AVPlayer] = []
    /// Each deck's periodic time observer, to take off its player when it's cleared.
    @ObservationIgnored private var tickers: [Any?] = [nil, nil]
    @ObservationIgnored private var active = 0 { didSet { isLive = live[active] } }
    /// Whether each deck's stream is live.
    @ObservationIgnored private var live = [false, false]
    @ObservationIgnored private var gains: [Float] = [1, 0]
    /// Each deck's song's `loudnessDb`, for Match loudness: a loud song is turned down on its own deck.
    @ObservationIgnored private var loudness: [Double?] = [nil, nil]
    /// Smart crossfade: where each deck's song really ends, once it's known, and the looks that find out.
    @ObservationIgnored private var musicEnds: [Double?] = [nil, nil]
    @ObservationIgnored private var edgeTasks: [[Task<Void, Never>]] = [[], []]
    /// When each deck's stream stops working (`expiresAt`): one paused overnight won't play on.
    @ObservationIgnored private var expiries: [Date?] = [nil, nil]
    /// Songs passed over in a row because YouTube won't play them.
    @ObservationIgnored private var passedOver = 0
    /// So many and the music stops: something else is wrong.
    private static let mostPassedOver = 10
    /// Each deck's playlist loader, which its asset only holds weakly.
    @ObservationIgnored private var loaders: [PlaylistLoader?] = [nil, nil]
    /// Watches each deck's item for a stream that won't load (a 403, say).
    @ObservationIgnored private var failures: [NSKeyValueObservation?] = [nil, nil]
    /// The idle deck holds this queue index, loaded and ready to start.
    @ObservationIgnored private var ready: (index: Int, deck: Int)?
    /// That song: a new queue can have it elsewhere.
    @ObservationIgnored private var readySong: String?
    @ObservationIgnored private var preparing: Task<Void, Never>?
    /// A song that may be played any moment, its stream on its way (`expect`).
    @ObservationIgnored private var expected: (videoID: String, stream: Task<ResolvedStream, any Error>)?
    @ObservationIgnored private var fading: Task<Void, Never>?
    /// Bumped on every jump, so a stream that resolves late for an old song is dropped, and Autoplay's songs don't
    /// bring another jump.
    @ObservationIgnored private var generation = 0 { didSet { resumeAfterTopUp = false } }
    @ObservationIgnored private var unshuffled: [QueueItem] = []
    /// When the current song was asked for, and from where, until it's heard.
    @ObservationIgnored private var askedAt: (time: Date, position: Double)?
    /// The current song isn't loaded (it's from the last launch, the queue ended on it, or it wouldn't load): Play
    /// loads it, from where the playhead is.
    @ObservationIgnored private var needsLoad = false
    /// Paused by the person: Next and Previous go to their song and leave it paused. Not so where the music stopped by
    /// itself (the queue's end, a song that won't load) or hasn't begun since launch: there they play.
    @ObservationIgnored private var isPaused = false

    init(resolve: @escaping Resolver, radio: Radio? = nil, report: Report? = nil, musicEdge: MusicEdge? = nil) {
        self.resolve = resolve
        self.musicEdge = musicEdge
        self.radio = radio
        self.report = report
        for n in 0..<2 { install(deck: n) }
        NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let ended = ObjectIdentifier(note.object as AnyObject)
            MainActor.assumeIsolated { self?.itemEnded(ended) }
        }
        registerRemoteCommands()
        OpusServer.shared.refused = { [weak self] deck in self?.streamRefused(on: deck) }
    }

}

// MARK: - Commands

extension Player {
    /// Replaces the queue and starts playing `items[index]`, `seconds` in; `recording` goes into Recently played.
    func play(_ items: [QueueItem], startingAt index: Int = 0, at seconds: Double = 0, from source: String? = nil,
              recording played: ShelfItem? = nil) {
        guard items.indices.contains(index) else { return }   // a download may have no songs yet
        if let played { recent.add(played) }
        forgetTopUp()
        self.source = source
        queue = items
        unshuffled = items
        start(index, at: seconds)
        if isShuffled { reshuffle() }
    }

    /// Up Next drag-to-reorder. The playing song stays playing wherever it lands.
    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        editQueue { $0.move(fromOffsets: source, toOffset: destination) }
    }

    /// Removes songs from the queue; the playing one stays.
    func remove(atOffsets offsets: IndexSet) {
        // `index` read in the edit, after a crossfade finishes: mid-fade, the song coming in is the one to keep.
        editQueue { $0.remove(atOffsets: IndexSet(offsets.filter { $0 != index })) }
    }

    /// Applies a queue edit, then finds the playing song again and reloads what's next. A crossfade finishes first, so
    /// it's in `edit` that `index` is the playing song's: before, it may still be the one going out.
    private func editQueue(_ edit: (inout [QueueItem]) -> Void) {
        if fade != nil { finishFade() }
        let playing = current?.id
        edit(&queue)
        index = queue.firstIndex { $0.id == playing }
        publishNowPlaying(queueChanged: true)
        prepareNext()
    }

    private func reshuffle() {
        guard index != nil else { return }
        if isShuffled {
            unshuffled = queue
            editQueue { queue in
                let next = (index ?? -1) + 1
                queue = Array(queue[..<next]) + queue[next...].shuffled()
            }
        } else {
            // The original order, minus songs removed since; songs added since keep their place at the end.
            let now = Set(queue.map(\.id)), before = Set(unshuffled.map(\.id))
            editQueue { $0 = unshuffled.filter { now.contains($0.id) } + $0.filter { !before.contains($0.id) } }
        }
    }

    func togglePlay() {
        guard let i = index else { return }
        if needsLoad { return start(i, at: position) }
        if fade != nil { finishFade() }
        if !isPlaying, isExpired(deck: active) { return start(index ?? i, at: position) }
        isPlaying.toggle()
        isPaused = !isPlaying
        position = clock   // as it stopped, if nobody was looking
        if isPlaying { decks[active].play() } else { decks[active].pause() }
        publishNowPlaying()
    }

    func next() {
        if fade != nil { return finishFade() }   // a skip mid-fade lands on the incoming song
        if let ready, !needsLoad, !isExpired(deck: ready.deck) {
            if let length = skipFade {
                crossfade(to: ready, length: length)
            } else {
                cut(to: ready)
            }
        } else if let n = nextIndex() {
            start(n, staysPaused: true, passesOver: true)
        } else {
            topUp()   // the last try may have failed
            if toppingUp != nil { resumeAfterTopUp = true }
        }
    }

    func previous() {
        if (position > 3 && !isLive) || (index ?? 0) == 0 { return seek(to: 0) }
        skipBack(to: index! - 1)
    }

    /// Jumps straight to the previous track in the queue (used by Cover swipe-right),
    /// only restarting the current song if already at index 0.
    func skipToPreviousTrack() {
        if let index, index > 0 {
            skipBack(to: index - 1)
        } else {
            seek(to: 0)
        }
    }

    /// Not in a live stream: it has nothing to seek to.
    func seek(to seconds: Double) {
        guard !isLive else { return }
        if let fade {   // in the song shown: the one going out, until halfway
            if active == fade.fromDeck { leaveFade() } else { finishFade() }
        }
        // Exact: by default AVFoundation lands on the playlist segment's start, up to 10 s early.
        let n = active, deck = decks[n]
        seeking[n] += 1
        deck.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                  toleranceBefore: .zero, toleranceAfter: .zero) { [weak self, weak deck] _ in
            Task { @MainActor in   // superseded or done, either way over
                guard let self, let deck, self.decks[n] === deck else { return }
                self.seeking[n] -= 1
                // Back from the song's end, where the deck stopped.
                if n == self.active, self.isPlaying, deck.currentItem != nil, deck.rate == 0 { deck.play() }
            }
        }
        position = seconds
        publishNowPlaying()
    }

    /// A time in a comment: the song from there, playing (as YouTube does), even before anything's loaded.
    func play(at seconds: Double) {
        guard let i = index else { return }
        if needsLoad { return start(i, at: seconds) }
        seek(to: seconds)
        if !isPlaying { togglePlay() }
    }

    /// Jumps to a queue index with a straight cut, `seconds` into it, and plays, unless the music's paused and
    /// `staysPaused`: for songs that weren't picked, but come next or before. One that comes next
    /// and YouTube won't play is passed over (`passesOver`), for the song after it.
    func start(_ i: Int, at seconds: Double = 0, staysPaused: Bool = false, passesOver: Bool = false) {
        guard queue.indices.contains(i) else { return }
        if !passesOver { passedOver = 0 }
        if seconds == 0, fade == nil, let ready, readySong == queue[i].videoID, !isExpired(deck: ready.deck) {
            isPaused = isPaused && staysPaused
            isPlaying = !isPaused
            needsLoad = false
            preparing?.cancel()
            resolvingPrevious = nil
            devLog("start \(queue[i].logged), already loaded")
            cut(to: (i, ready.deck))
            if position > 0 { seek(to: 0) }   // it waits where its music starts; picked, it plays from its first moment
            return
        }
        needsLoad = false
        generation += 1
        let gen = generation, deck = active, videoID = queue[i].videoID
        cancelFade()
        preparing?.cancel()
        resolvingPrevious = nil
        ready = nil
        for n in decks.indices { clear(deck: n) }
        index = i
        position = seconds
        duration = queue[i].duration ?? 0
        lastError = nil
        isPaused = isPaused && staysPaused
        isPlaying = !isPaused
        publishNowPlaying()
        let asked = Date.now
        askedAt = (asked, seconds)
        let song = queue[i].logged
        devLog("start \(song)")
        Task { [weak self] in
            guard let self else { return }
            do {
                let stream = try await self.takeExpected(videoID)
                guard gen == self.generation else { return }
                devLog(String(format: "resolved in %.2fs: ", Date.now.timeIntervalSince(asked)) + stream.summary)
                self.passedOver = 0
                self.load(stream, on: deck)
                // Past the mark, it went into History when it got there last time.
                if seconds > 0, seconds >= min(30, self.duration / 2) { self.reported[deck] = true }
                let from = self.position   // `seconds`, or where a seek has put the playhead since
                if from > 0, !stream.isLive {   // there before it's heard
                    self.seeking[deck] += 1
                    await self.decks[deck].seek(to: CMTime(seconds: from, preferredTimescale: 600),
                                                toleranceBefore: .zero, toleranceAfter: .zero)
                    guard gen == self.generation else { return }
                    self.seeking[deck] -= 1
                }
                self.setGains(deck: deck, to: 1)
                if self.isPlaying { self.decks[deck].play() }
                self.prepareNext()
            } catch {
                guard gen == self.generation else { return }
                devLog("couldn't play \(song): \(error)")
                if passesOver, Self.isRefusal(error), self.passedOver < Self.mostPassedOver,
                   let next = self.nextIndex(), next != self.index {
                    self.passedOver += 1
                    return self.start(next, staysPaused: true, passesOver: true)
                }
                self.lastError = error.localizedDescription
                self.isPlaying = false
                self.needsLoad = true
                self.publishNowPlaying()
            }
        }
    }

    /// This song may be played any moment (it's chosen in a list, or the last launch left off on it): its stream is
    /// found now, so that Play only has to load it. One at a time, and each only once: nobody else asks for it.
    func expect(_ videoID: String) {
        guard expected?.videoID != videoID, needsLoad || current?.videoID != videoID,
              ready == nil || readySong != videoID else { return }
        expected?.stream.cancel()
        expected = (videoID, Task { [resolve] in try await resolve(videoID) })
    }

    /// The song's stream: the one expected, unless it failed or has run out since.
    private func takeExpected(_ videoID: String) async throws -> ResolvedStream {
        let early = expected
        expected = nil
        if let early, early.videoID == videoID {
            if let stream = try? await early.stream.value,
               stream.expiresAt.map({ $0 > .now.addingTimeInterval(30) }) ?? true { return stream }
        } else {
            early?.stream.cancel()
        }
        return try await resolve(videoID)
    }

    /// YouTube won't play this song, whatever comes of the others. Not so offline, or signed out.
    private static func isRefusal(_ error: any Error) -> Bool {
        switch error {
        case YTMError.unplayable, YTMError.ageRestricted, YTMError.premiumOnly, YTMError.noAudioStream, YTMError.gone:
            true
        default: false
        }
    }

    // MARK: - Decks

    private func isExpired(deck n: Int) -> Bool { expiries[n].map { $0 < .now.addingTimeInterval(30) } ?? false }

    private func tick(deck n: Int, at time: CMTime) {
        guard n == active, seeking[n] == 0, let item = decks[n].currentItem else { return }
        play(on: time.seconds)
        reportIfDue(deck: n)
        // Away from where it was put, so it's heard.
        let isHeard = askedAt.map { abs(position - $0.position) > 0.05 } ?? (position > 0)
        if isHeard, item.preferredForwardBufferDuration > 0 { item.preferredForwardBufferDuration = 0 }
        if isHeard, let askedAt {
            devLog(String(format: "playing after %.2fs", Date.now.timeIntervalSince(askedAt.time)))
            self.askedAt = nil
            if let was = OutputBuffer.lengthen() { devLog("audio cycle \(was) → \(OutputBuffer.frames) frames") }
        }
        if let total = length(of: item), total != duration {
            duration = total
            publishNowPlaying()
        }
        // Smart: the fade ends where the music does, not after a silent outro.
        let musicEnd = settings.start == .smart ? min(duration, musicEnds[n] ?? duration) : duration
        let left = (musicEnd - position) / Double(sound.speed)   // seconds, at this speed
        guard offersCrossfade, fade == nil, repeats != .one, isPlaying, let ready, let i = index, duration > 0,
              !isExpired(deck: ready.deck) else { return }
        let sameAlbum = sameAlbum(i, ready.index)
        // At most half the song coming in, or a short one would be over before it's shown. That, and whether AirPlay
        // rules the fade out (`fadeSettings` asks each deck), only once one could start.
        guard let length = Crossfade.length(reason: .natural, settings: settings, sameAlbum: sameAlbum), left <= length,
              left <= (self.length(of: decks[ready.deck].currentItem) ?? .infinity) / 2 / Double(sound.speed),
              Crossfade.length(reason: .natural, settings: fadeSettings, sameAlbum: sameAlbum) != nil
        else { return }
        crossfade(to: ready, length: max(0.1, left), isNatural: true)
    }

    /// The clock has moved on by itself.
    private func play(on seconds: Double) {
        if abs(seconds - shownClock) >= 1 || isSeen() { position = seconds } else { clock = seconds }
    }

    /// Nil until it's known.
    private func length(of item: AVPlayerItem?) -> Double? {
        guard let item else { return nil }
        let end = item.forwardPlaybackEndTime, seconds = end.isNumeric ? end.seconds : item.duration.seconds
        return seconds.isFinite && seconds > 0 ? seconds : nil
    }

    private func itemEnded(_ item: ObjectIdentifier) {
        // A song can be shorter than the fade into it.
        if let fade, holds(item, on: fade.toDeck) { finishFade() }
        guard holds(item, on: active), fade == nil else { return }
        if seeking[active] > 0, position < duration - 0.1 { return }   // sought back just as it ended: it plays on
        if let previous = previousIndex {
            start(previous, staysPaused: true)
        } else if repeats == .one, !isLive {   // a live stream has no start to go back to
            reported[active] = false   // each time is a play of its own
            seek(to: 0)                // and plays on from there
        } else if let ready, !isExpired(deck: ready.deck) {
            cut(to: ready)   // gapless: the next song is already loaded
        } else if let n = nextIndex() {
            start(n, staysPaused: true, passesOver: true)
        } else {
            topUp()   // the last try may have failed
            isPlaying = false
            clear(deck: active)   // played to its end: it would stay there
            position = 0
            needsLoad = true
            resumeAfterTopUp = toppingUp != nil
            publishNowPlaying()
        }
    }

    /// Loads the next song onto the idle deck, silent and paused. Not in a crossfade, which has both decks, nor while
    /// Previous waits for one: their end does it.
    private func prepareNext() {
        topUp()
        guard fade == nil, resolvingPrevious == nil else { return }
        preparing?.cancel()
        ready = nil
        let deck = 1 - active, gen = generation
        clear(deck: deck)
        guard let n = nextIndex() else { return }
        let videoID = queue[n].videoID
        preparing = Task { [weak self] in
            guard let self, let stream = try? await self.resolve(videoID),
                  gen == self.generation, !Task.isCancelled else { return }
            self.load(stream, on: deck)
            self.setGains(deck: deck, to: 0)
            self.ready = (n, deck)
            self.readySong = videoID
            devLog("next ready: \(self.queue[n].logged) (\(stream.summary))")
            self.skipLeadingSilence(stream, on: deck, index: n)
        }
    }

    private func load(_ stream: ResolvedStream, on deck: Int) {
        let item: AVPlayerItem
        if let url = OpusServer.shared.url(for: stream, deck: deck) {
            loaders[deck] = nil
            item = AVPlayerItem(url: url)
            // Its first seconds are here already (`ResolvedStream.start`): enough to start on, a tenth of a second
            // sooner. Once it's heard, macOS decides how far ahead to read (`tick`).
            item.preferredForwardBufferDuration = 2
        } else if let playlist = stream.playlist {
            let (asset, loader) = PlaylistLoader.asset(playing: playlist)
            loaders[deck] = loader
            item = AVPlayerItem(asset: asset)
        } else {
            loaders[deck] = nil
            item = AVPlayerItem(url: stream.url)
            // YouTube's AAC files are fragmented MP4 whose header also states the full length, and
            // AVFoundation counts both: it reports twice the length and plays on past the end without
            // ever posting didPlayToEndTime. Stopping at the real length fixes both.
            if !stream.isHLS, let seconds = stream.duration {
                item.forwardPlaybackEndTime = CMTime(seconds: seconds, preferredTimescale: 1000)
            }
        }
        expiries[deck] = stream.expiresAt
        loudness[deck] = stream.loudnessDb
        live[deck] = stream.isLive
        if deck == active { isLive = stream.isLive }
        item.audioTimePitchAlgorithm = pitchAlgorithm
        tracking[deck] = stream.tracking
        reported[deck] = false
        let id = ObjectIdentifier(item)
        if let late = stream.lateTracking {
            Task { [weak self] in
                guard let tracking = await late.value, let self, self.holds(id, on: deck) else { return }
                self.tracking[deck] = tracking
            }
        }
        failures[deck] = item.observe(\.status) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor in self?.itemFailed(id, on: deck) }
        }
        decks[deck].replaceCurrentItem(with: item)
        findMusicEnd(stream, on: deck)
    }

    /// A stream that won't load. The playing song stops and says why, rather than sitting at 0:00;
    /// a next song that won't load is let go, to be fetched again when it's due.
    private func itemFailed(_ item: ObjectIdentifier, on deck: Int) {
        guard let current = decks[deck].currentItem, ObjectIdentifier(current) == item else { return }
        devLog("deck \(deck) couldn't load: \(current.error?.localizedDescription ?? "no reason given")")
        if ready?.deck == deck {
            ready = nil
        } else if let fade, deck == fade.toDeck {
            start(fade.to)   // it's due now
        } else if deck == active, let previous = previousIndex {
            start(previous, staysPaused: true)
        } else if deck == active, fade == nil {
            lastError = current.error?.localizedDescription ?? "This stream won't play."
            isPlaying = false
            needsLoad = true
            publishNowPlaying()
        }
    }

    /// googlevideo stopped giving a deck's song partway (`OpusServer`, which has had `YTMClient` find a way round:
    /// a new visitor ID, else HLS). The playing song is fetched again and goes on from where it is, a paused one at
    /// the next Play; a next song is fetched again now.
    private func streamRefused(on deck: Int) {
        if fade != nil { finishFade() }
        if deck == active, let i = index {
            if isPlaying { start(i, at: position) } else { needsLoad = true }
        } else if ready?.deck == deck {
            prepareNext()
        }
    }

    /// Starts the ready deck at once, no fade.
    private func cut(to target: (index: Int, deck: Int)) {
        generation += 1
        clear(deck: active)
        show(target.index, on: target.deck)
        ready = nil
        setGains(deck: target.deck, to: 1)
        if isPlaying { decks[target.deck].play() }
        publishNowPlaying()
        prepareNext()
    }

    /// The other deck's song is the current one now, its own time and length with it: the last song's would show
    /// until this one's first tick, for as long as it's loading.
    private func show(_ i: Int, on deck: Int) {
        active = deck
        index = i
        lastError = nil
        position = decks[deck].currentTime().seconds
        duration = queue[i].duration ?? 0
    }

    // ponytail: the ramp steps `volume` at 30 Hz from the main actor. Smooth enough to hear as a fade;
    // move to AVAudioMix volume ramps or the tap if it ever stutters under load.
    private func crossfade(to target: (index: Int, deck: Int), length: Double, isNatural: Bool = false) {
        let from = active
        generation += 1
        ready = nil
        devLog(String(format: "crossfade %.1fs into ", length) + queue[target.index].logged)
        fade = Fade(to: target.index, length: length, fromDeck: from, toDeck: target.deck, isNatural: isNatural)
        decks[target.deck].play()
        let began = Date.now
        fading = Task { [weak self] in
            while let self, !Task.isCancelled {
                let t = Date.now.timeIntervalSince(began) / length
                let g = Crossfade.gains(at: t, curve: self.settings.curve)
                self.gains[from] = g.out
                self.gains[target.deck] = g.in
                self.applyGains()
                if t >= 0.5, self.active == from {   // Now Playing switches at the midpoint
                    self.show(target.index, on: target.deck)
                    self.publishNowPlaying()
                }
                if t >= 1 { return self.finishFade() }
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }

    /// Completes the fade at once: the incoming song plays at full volume, the other stops.
    private func finishFade() {
        guard let fade else { return }
        fading?.cancel()
        fading = nil
        self.fade = nil
        clear(deck: fade.fromDeck)
        if active != fade.toDeck { show(fade.to, on: fade.toDeck) }
        setGains(deck: fade.toDeck, to: 1)
        publishNowPlaying()
        prepareNext()
    }

    /// Gives up the fade for the song going out: it plays on at full volume, and the one coming in stops.
    private func leaveFade() {
        cancelFade()
        setGains(deck: active, to: 1)
        prepareNext()
    }

    private func cancelFade() {
        fading?.cancel()
        fading = nil
        fade = nil
    }

    private func setGains(deck: Int, to gain: Float) {
        gains[deck] = gain
        gains[1 - deck] = 1 - gain
        applyGains()
    }

    private func applyGains() {
        for (n, deck) in decks.enumerated() {
            deck.volume = gains[n] * sound.level(loudnessDb: loudness[n]) * volume
        }
    }

    /// Where Next goes. A song that repeats goes back to its own start instead (`itemEnded`).
    private func nextIndex() -> Int? {
        guard let i = index else { return nil }
        if i + 1 < queue.count { return i + 1 }
        return repeats == .all && !queue.isEmpty ? 0 : nil
    }

    /// Consecutive tracks of one album play gapless instead of crossfading.
    private func sameAlbum(_ a: Int, _ b: Int) -> Bool {
        b == a + 1 && queue[a].albumID != nil && queue[a].albumID == queue[b].albumID
    }
}

// MARK: - Clearing decks

extension Player {
    /// A new, empty player on deck `n`, silent until its gains are set.
    private func install(deck n: Int) {
        let deck = AVPlayer()
        deck.volume = 0
        deck.defaultRate = sound.speed   // what play() starts at
        tickers[n] = deck.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10),
                                                  queue: .main) { [weak self, weak deck] time in
            MainActor.assumeIsolated {
                guard let self, let deck, self.decks[n] === deck else { return }   // not a cleared one's last tick
                self.tick(deck: n, at: time)
            }
        }
        if decks.indices.contains(n) { decks[n] = deck } else { decks.append(deck) }
        seeking[n] = 0
    }

    /// Stops and empties deck `n`: a new player takes its place at once, and the old one is stopped, emptied
    /// and let go off the main thread. AVFoundation can hold `replaceCurrentItem` and the item's release
    /// until a download that's slow to come lets go, which froze the app while a song was loading.
    private func clear(deck n: Int) {
        expiries[n] = nil
        live[n] = false
        if n == active { isLive = false }
        let old = ClearedDeck(player: decks[n], ticker: tickers[n], failure: failures[n])
        failures[n] = nil
        install(deck: n)
        DispatchQueue.global(qos: .utility).async { old.empty() }
    }
}

// MARK: - Sound and skipping back

extension Player {
    /// Settings › Sound changed: both decks follow, the one fading in too.
    private func applySound() {
        applyGains()
        for deck in decks {
            deck.currentItem?.audioTimePitchAlgorithm = pitchAlgorithm
            deck.defaultRate = sound.speed
            if deck.rate != 0 { deck.rate = sound.speed }
        }
        publishNowPlaying()
    }

    /// Keeps the pitch at other speeds, the best way for music. At its own speed there's nothing to keep, and a song
    /// starts sooner without.
    private var pitchAlgorithm: AVAudioTimePitchAlgorithm { sound.speed == 1 ? .varispeed : .spectral }

    /// Seconds to fade on a skip, or nil for a straight cut: until a song is heard, there's nothing to fade.
    private var skipFade: Double? {
        guard isPlaying, decks[active].rate > 0 else { return nil }
        return Crossfade.length(reason: .skip, settings: fadeSettings, sameAlbum: false)
    }

    /// Where the song Previous is waiting for is by now: the queue may have changed, or lost it.
    private var previousIndex: Int? {
        resolvingPrevious.flatMap { previous in queue.firstIndex { $0.id == previous.id } }
    }

    /// Previous, onto the song before. With Quick fade on, that song loads on the idle deck while this
    /// one plays on, then fades in over 0.8 s; otherwise (or mid-fade) a straight cut.
    private func skipBack(to i: Int) {
        guard fade == nil, let length = skipFade else { return start(i, staysPaused: true) }
        generation += 1
        let gen = generation, deck = 1 - active, item = queue[i]
        preparing?.cancel()
        ready = nil
        clear(deck: deck)
        resolvingPrevious = item
        preparing = Task { [weak self] in
            let stream = try? await self?.resolve(item.videoID)
            guard let self, gen == self.generation, !Task.isCancelled else { return }
            let i = self.previousIndex
            self.resolvingPrevious = nil
            guard let i else { return self.prepareNext() }
            guard let stream else { return self.start(i, staysPaused: true) }   // start says why it won't play
            self.load(stream, on: deck)
            self.setGains(deck: deck, to: 0)
            if self.isPlaying { self.crossfade(to: (i, deck), length: length) } else { self.cut(to: (i, deck)) }
        }
    }
}

// MARK: - Radio and Autoplay

extension Player {
    /// Plays songs like `seed`, it first: its radio, which Autoplay then keeps going. The song
    /// that's playing keeps playing, with its radio after it, rather than starting over.
    func playRadio(from seed: QueueItem) async {
        guard let radio else { return }
        let songs: RadioSongs
        do {
            songs = try await radio(.song(seed.videoID))
        } catch {
            lastError = "Couldn't start \(seed.title) Radio. \(error.localizedDescription)"
            return
        }
        guard !songs.items.isEmpty else { return }
        if current?.videoID == seed.videoID {
            // Mid-fade, it's the song going out: at its end it stays, with its radio after it. One that was skipped has
            // been heard, and the radio starts with it.
            if fade?.isNatural == true, active == fade?.fromDeck { leaveFade() }
            playAfterCurrent(songs.items.filter { $0.videoID != seed.videoID }, from: "\(seed.title) Radio")
        } else {
            play(songs.items, from: "\(seed.title) Radio")
        }
        station = songs.more   // Autoplay carries on with this radio
    }

    /// Keeps the current song, with `items` after it in place of what was coming (a radio started
    /// mid-song); with no song, `items` start now. `recording` goes into Recently played.
    func playAfterCurrent(_ items: [QueueItem], from source: String, recording played: ShelfItem? = nil) {
        if fade != nil { finishFade() }   // the song coming in is the one to keep
        guard let current else { return play(items, from: source, recording: played) }
        if let played { recent.add(played) }
        forgetTopUp()
        self.source = source
        editQueue { $0 = [current] + items.filter { $0.videoID != current.videoID } }
        unshuffled = queue
        if isShuffled { reshuffle() }
    }

    /// With Autoplay on and the queue down to its last song or two, adds songs not queued already, marked
    /// as Autoplay's: the next page of the radio it's on, or else the radio of the last song. A thin page
    /// (a DJ set's radio can start with three songs) brings the next ones too, as YouTube Music's does.
    func topUp() {
        guard autoplay, repeats != .all, toppingUp == nil, let radio, let i = index, queue.count - i <= 2,
              let last = queue.last?.videoID else { return }
        let from = station.map(RadioFrom.more) ?? .song(last)
        guard from != toppedUpFrom else { return }
        toppedUpFrom = from
        toppingUp = Task { [weak self] in
            let first = try? await radio(from)
            guard let self, !Task.isCancelled else { return }
            guard var page = first else {   // to be asked again, from the last song's radio
                self.toppingUp = nil
                self.toppedUpFrom = nil
                self.station = nil
                self.resumeAfterTopUp = false
                return
            }
            var queued = Set(self.queue.map(\.videoID))
            var more: [QueueItem] = []
            for _ in 0..<3 {
                more += page.items.filter { queued.insert($0.videoID).inserted }.map { item in
                    var item = item
                    item.isAutoplay = true
                    return item
                }
                guard more.count < 10, let next = page.more, let nextPage = try? await radio(.more(next)) else { break }
                page = nextPage
            }
            guard !Task.isCancelled else { return }
            self.toppingUp = nil
            self.station = page.more
            devLog("autoplay: \(more.count) songs from " + {
                switch from {
                case .song(let id): "the radio of " + loggedSong(nil, id)
                case .more: "the radio's next page"
                }
            }())
            guard !more.isEmpty else { return }
            self.queue.append(contentsOf: more)
            self.publishNowPlaying(queueChanged: true)
            if self.resumeAfterTopUp, let i = self.index {
                self.resumeAfterTopUp = false
                self.start(i + 1, staysPaused: true)
            } else if self.ready?.index != self.nextIndex() {
                self.prepareNext()
            }
        }
    }

    /// Autoplay off: the songs it added and that haven't played go.
    func dropAutoplay() {
        forgetTopUp()
        editQueue { queue in
            let now = index ?? -1
            queue = queue.enumerated().filter { !$0.element.isAutoplay || $0.offset <= now }.map(\.element)
        }
    }

    /// A new queue: whatever Autoplay was fetching, or had fetched for, was for the old one.
    private func forgetTopUp() {
        toppingUp?.cancel()
        toppingUp = nil
        toppedUpFrom = nil
        station = nil
        resumeAfterTopUp = false
    }

    /// A song heard for 30 s, or half of a short one, is reported once: as on YouTube Music, it
    /// goes into the account's History.
    private func reportIfDue(deck n: Int) {
        guard let report, let tracking = tracking[n], !reported[n], duration > 0, position >= min(30, duration / 2)
        else { return }
        reported[n] = true
        let played = position
        Task { await report(tracking, played) }
    }
}

// MARK: - Between launches

extension Player {
    /// What's playing, to save at quit.
    var saved: SavedQueue? {
        index.map { i in
            var items = queue
            items[i].isLive = isLive ? true : nil
            return SavedQueue(items: items, index: i, position: position, source: source)
        }
    }

    /// Opens on what was playing at the last quit, paused; nothing loads until Play.
    func restore(_ saved: SavedQueue) {
        guard index == nil, saved.items.indices.contains(saved.index) else { return }
        queue = saved.items
        unshuffled = saved.items
        index = saved.index
        position = saved.position
        duration = saved.items[saved.index].duration ?? 0
        isLive = saved.items[saved.index].isLive == true
        source = saved.source
        needsLoad = true
        publishNowPlaying()
    }
}

// MARK: - Adding to the queue

extension Player {
    /// Clears all upcoming songs after the currently playing one (read after a crossfade finishes, as `remove`).
    func clearUpcoming() {
        editQueue { $0.removeSubrange(min((index ?? -1) + 1, $0.count)...) }
    }

    /// Inserts a song at `offset`, never before the playing one: a crossfade finishing moves that on a place.
    func insert(_ item: QueueItem, at offset: Int) {
        editQueue { $0.insert(item, at: min(max(offset, (index ?? -1) + 1), $0.count)) }
    }

    /// Inserts songs right after the current one.
    func playNext(_ items: [QueueItem]) {
        editQueue { $0.insert(contentsOf: items, at: (index ?? -1) + 1) }
        if index == nil { start(0) }
    }

    /// Adds songs after the queued ones, ahead of any Autoplay added.
    func addToQueue(_ items: [QueueItem]) {
        if fade != nil { finishFade() }
        let after = (index ?? -1) + 1, next = upNext?.id
        let at = queue[after...].firstIndex(where: \.isAutoplay) ?? queue.endIndex
        queue.insert(contentsOf: items, at: at)
        if index == nil { return start(0) }
        publishNowPlaying(queueChanged: true)
        if ready == nil || upNext?.id != next {
            prepareNext()   // another song is next, or none was ready
        }
    }
}

// MARK: - Smart crossfade

extension Player {
    /// Learns where this deck's song really ends, so the fade can end with its music.
    private func findMusicEnd(_ stream: ResolvedStream, on deck: Int) {
        musicEnds[deck] = nil
        edgeTasks[deck].forEach { $0.cancel() }   // the song they were about has gone
        edgeTasks[deck] = []
        guard offersCrossfade, settings.start == .smart, let musicEdge,
              let item = decks[deck].currentItem else { return }
        let id = ObjectIdentifier(item)
        edgeTasks[deck].append(Task { [weak self] in
            guard let end = await musicEdge(stream, true), let self, self.holds(id, on: deck) else { return }
            self.musicEnds[deck] = end
            devLog(String(format: "smart: the music ends at %.1fs of %.1fs", end, stream.duration ?? 0))
        })
    }

    /// The next song starts where its music does, unless it carries straight on from this one (an album
    /// played gapless).
    private func skipLeadingSilence(_ stream: ResolvedStream, on deck: Int, index n: Int) {
        guard offersCrossfade, settings.start == .smart, let musicEdge, let i = index,
              let item = decks[deck].currentItem,
              !(settings.gaplessAlbums && sameAlbum(i, n)) else { return }
        let id = ObjectIdentifier(item)
        edgeTasks[deck].append(Task { [weak self] in
            guard let start = await musicEdge(stream, false), start > 0.25, let self, self.holds(id, on: deck),
                  self.ready?.deck == deck, self.decks[deck].rate == 0 else { return }
            await self.decks[deck].seek(to: CMTime(seconds: start, preferredTimescale: 600),
                                        toleranceBefore: .zero, toleranceAfter: .zero)
            devLog(String(format: "smart: the next song's music starts at %.1fs", start))
        })
    }

    private func holds(_ item: ObjectIdentifier, on deck: Int) -> Bool {
        decks[deck].currentItem.map(ObjectIdentifier.init) == item
    }
}

/// A deck's old player, handed whole to a background queue to stop and let go of: nothing on the main actor
/// keeps it, so it's only ever touched there, one thread at a time.
private struct ClearedDeck: @unchecked Sendable {
    let player: AVPlayer
    let ticker: Any?
    let failure: NSKeyValueObservation?

    func empty() {
        player.pause()
        if let ticker { player.removeTimeObserver(ticker) }
        failure?.invalidate()
        player.replaceCurrentItem(with: nil)
    }
}
