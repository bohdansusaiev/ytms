import AVFoundation
import os
import Synchronization
import Testing
@testable import YTMKit
@testable import ytms

/// What the player's fuzz test found, each on its own. Silent songs on real decks.
@MainActor
struct PlayerTests {
    /// The song coming in was stopped, its deck taken for what's next, or lost from the queue.
    @Test(arguments: ["Play Next", "Add to Queue", "Shuffle", "Autoplay off", "an artist's radio"])
    func aQueueEditMidFadeKeepsTheSongComingIn(edit: String) async throws {
        let player = try await makePlayer(["a": 9, "b": 8, "c": 7])
        var items = (["a", "b"] + Array(repeating: "c", count: 30)).map(song)
        items[1].isAutoplay = true
        player.play(items)
        try await ready(player)
        player.next()
        #expect(player.fade != nil)
        switch edit {
        case "Play Next": player.playNext([song("c")])
        case "Add to Queue": player.addToQueue([song("c")])
        case "Shuffle": player.isShuffled = true
        case "Autoplay off": keepingDefaults { player.autoplay = false }
        default: player.playAfterCurrent([song("c")], from: "Radio")
        }
        #expect(player.current?.id == items[1].id)
        #expect(player.index == (edit == "an artist's radio" ? 0 : 1), "nothing's been passed over")
        try await hears("b", player)
    }

    /// Autoplay's songs came while one song faded into the next, whose deck was taken for what's after it.
    @Test func autoplaysSongsComeMidFade() async throws {
        let fades = OSAllocatedUnfairLock(initialState: false)
        let player = try await makePlayer(["a": 9, "b": 8, "c": 7], radio: { _ in
            while !fades.withLock(\.self) { try await Task.sleep(for: .milliseconds(5)) }
            return Player.RadioSongs(items: [song("c")], more: nil)
        })
        keepingDefaults { player.autoplay = true }
        player.play(["a", "b"].map(song))
        try await ready(player)
        player.next()
        fades.withLock { $0 = true }
        while player.queue.count < 3, player.fade != nil { await Task.yield() }
        #expect(player.queue.count == 3 && player.fade != nil)
        try await hears("b", player)
    }

    /// A song that came late took the deck of the one skipped to meanwhile.
    /// The next song in the queue is loaded already: picked from a list, it's not asked for again.
    @Test func pickingTheSongThatsReadyPlaysItAtOnce() async throws {
        let asked = Mutex<[String]>([])
        let file = try await silence(seconds: 60)
        let player = Player(resolve: { id in
            asked.withLock { $0.append(id) }
            return .local(file, duration: 60, loudnessDb: nil)
        })
        player.play(["a", "b"].map(song))
        try await hears("a", player)
        try await ready(player)
        player.play(["x", "b", "c"].map(song), startingAt: 1)
        try await hears("b", player)
        try await ready(player)
        #expect(asked.withLock(\.self) == ["a", "b", "c"])
        #expect(player.index == 1)
    }

    /// Chosen in a list, a song is on its way before the click that plays it; that click doesn't ask again.
    @Test func aSongThatsExpectedIsFoundOnce() async throws {
        let asked = Mutex<[String]>([])
        let file = try await silence(seconds: 60)
        let player = Player(resolve: { id in
            asked.withLock { $0.append(id) }
            return .local(file, duration: 60, loudnessDb: nil)
        })
        player.expect("a")
        player.expect("a")
        try await wait { asked.withLock(\.count) == 1 }
        #expect(!player.isPlaying && player.current == nil)
        player.play([song("a")])
        try await hears("a", player)
        player.expect("a")   // it's playing
        #expect(asked.withLock(\.self) == ["a"])
        player.play([song("b")])
        try await hears("b", player)
        #expect(asked.withLock(\.self) == ["a", "b"])
    }

    /// Offline when it was chosen: Play tries again.
    @Test func aSongExpectedInVainIsAskedForAgain() async throws {
        let asked = Mutex(0)
        let file = try await silence(seconds: 60)
        let player = Player(resolve: { _ in
            let times = asked.withLock { $0 += 1; return $0 }
            if times == 1 { throw URLError(.notConnectedToInternet) }
            return .local(file, duration: 60, loudnessDb: nil)
        })
        player.expect("a")
        try await wait { asked.withLock(\.self) == 1 }
        player.play([song("a")])
        try await hears("a", player)
    }

    @Test func nextWhileASongIsLoading() async throws {
        let player = try await makePlayer(["a": 9, "b": 8, "c": 7], wait: ["a": 300])
        player.play(["a", "b"].map(song))
        player.addToQueue([song("c")])   // b is ready before a
        try await wait { player.decks.contains { $0.currentItem != nil } }
        player.next()
        try await hears("b", player)
    }

    /// Previous called off a song still loading: with the one before it then removed, nothing was left to play.
    @Test func previousWhileASongIsLoading() async throws {
        let player = try await makePlayer(["a": 9, "b": 8], wait: ["a": 300, "b": 300])
        player.play(["a", "b"].map(song), startingAt: 1)
        player.skipToPreviousTrack()
        player.remove(atOffsets: [0])
        try await hears("a", player)
    }

    /// A song that turned out not to play stopped the one Previous had brought.
    @Test func previousFromASongThatWontPlay() async throws {
        let player = try await makePlayer(["a": 9, "b": nil], wait: ["a": 100])
        player.play(["a", "b"].map(song), startingAt: 1)
        try await wait { player.decks[0].currentItem != nil }
        player.skipToPreviousTrack()   // before it's known not to play
        try await hears("a", player)
        #expect(player.lastError == nil)
    }

    /// Next twice, onto the last song: nothing comes after it to put its volume right.
    @Test func aFadeCutShortEndsAtFullVolume() async throws {
        let player = try await makePlayer(["a": 9, "b": 8])
        player.play(["a", "b"].map(song))
        try await ready(player)
        player.next()
        player.next()
        try await hears("b", player)
    }

    /// It started at the beginning all the same.
    @Test func aSeekWhileTheSongIsLoadingIsKept() async throws {
        let player = try await makePlayer(["a": 9], wait: ["a": 300])
        player.play([song("a")])
        player.seek(to: 5)
        try await hears("a", player)
        #expect(player.position >= 5)
    }

    /// A download with no songs yet: the song shown was looked for in an empty queue, and ytms crashed.
    @Test func playingNothingChangesNothing() async throws {
        let player = try await makePlayer(["a": 9, "b": 8])
        player.play(["a", "b"].map(song), startingAt: 1)
        try await hears("b", player)
        player.play([])
        try await hears("b", player)
        #expect(player.queue.count == 2)
    }

    /// The song coming in went to that time, though the one going out was still the one shown.
    @Test func aSeekMidFadeIsInTheSongShown() async throws {
        let player = try await makePlayer(["a": 9, "b": 8])
        player.play(["a", "b"].map(song))
        try await ready(player)
        player.next()
        player.seek(to: 2)
        #expect(player.current?.videoID == "a" && player.position == 2 && player.fade == nil)
        try await hears("a", player)
        #expect(player.position >= 2)
    }

    /// The same, once the song going out has ended: its deck has stopped by then.
    @Test func aSeekMidFadeAfterTheSongsEnd() async throws {
        let player = try await makePlayer(["a": 9, "b": 8])
        player.play(["a", "b"].map(song))
        try await ready(player)
        player.next()
        player.decks[0].pause()   // as at its end, which a busy Mac would miss: it's still shown only 0.4 s
        player.seek(to: 0.5)
        #expect(player.current?.videoID == "a")
        try await hears("a", player)
    }

    /// The end of a song shorter than the fade into it went unnoticed, and the music stopped there.
    @Test(arguments: [false, true]) func aSongShorterThanItsFade(skips: Bool) async throws {
        let player = try await makePlayer(["a": 4, "b": skips ? 0.5 : 1, "c": 8])
        keepingDefaults { player.settings.length = 3 }
        player.play(["a", "b", "c"].map(song))
        try await ready(player)
        if skips { player.next() }   // 0.8 s
        if !skips {   // a skip's fade is longer than that: b can be over before it's shown
            try await wait { player.current?.videoID != "a" }
            #expect(player.current?.videoID == "b", "it's heard, not over before it's shown")
        }
        try await hears("c", player)
    }

    /// Its own error stayed up for the next song, which waited for Play.
    @Test func nextAfterASongThatWontPlay() async throws {
        let player = try await makePlayer(["a": nil, "b": 8])
        player.play(["a", "b"].map(song))
        try await wait { player.lastError != nil }
        try await ready(player)
        player.next()
        try await hears("b", player)
        #expect(player.lastError == nil)
    }

    /// "Couldn't start … Radio" stayed up in place of the artist, for every song that followed.
    @Test func anErrorGoesWithItsSong() async throws {
        let player = try await makePlayer(["a": 1, "b": 8], radio: { _ in throw YTMError.unplayable("offline") })
        player.play(["a", "b"].map(song))
        await player.playRadio(from: song("c"))
        #expect(player.lastError != nil)
        try await hears("b", player)
        #expect(player.lastError == nil)
    }

    /// The next song's stream broke off as it faded in: it stood at 0:00, as if it played.
    @Test func aSongThatWontPlayMidFade() async throws {
        var faded = false
        for _ in 0..<20 where !faded {   // it has to be before it's known not to play, which can take no time at all
            let player = try await makePlayer(["a": 9, "b": nil])
            player.play(["a", "b"].map(song))
            for _ in 0..<100_000 where player.decks[1].currentItem == nil { await Task.yield() }
            player.next()
            faded = player.fade != nil
            try await wait { player.lastError != nil }
            #expect(player.current?.videoID == "b" && !player.isPlaying && player.lastError != nil)
        }
        #expect(faded)
    }

    /// Play did nothing for a song that wouldn't load, nor did a click on it.
    @Test func playTriesAgain() async throws {
        let online = OSAllocatedUnfairLock(initialState: false)
        let file = try await silence(seconds: 8)
        let player = Player(resolve: { _ in
            guard online.withLock(\.self) else { throw YTMError.unplayable("offline") }
            return .local(file, duration: 8, loudnessDb: nil)
        })
        player.play([song("a")])
        try await wait { player.lastError != nil }
        online.withLock { $0 = true }
        player.togglePlay()
        try await hears("a", player)
        #expect(player.lastError == nil)
    }

    /// Play did nothing once the queue had played to its end.
    @Test func playAfterTheEndStartsTheSongOver() async throws {
        let player = try await makePlayer(["a": 1])
        player.play([song("a")])
        try await wait { !player.isPlaying }
        #expect(!player.isPlaying && player.position == 0)
        player.togglePlay()
        try await hears("a", player)
    }

    /// The song held ready was still the first one, once Repeat was off or another had been added.
    @Test(arguments: [false, true]) func theLastSongOfARepeatingQueue(adds: Bool) async throws {
        let player = try await makePlayer(["a": 9, "b": 2, "c": 8])
        keepingDefaults { player.settings.enabled = false }
        player.repeats = .all
        player.play(["a", "b"].map(song), startingAt: 1)
        try await ready(player)
        if adds { player.addToQueue([song("c")]) } else { player.repeats = .off }
        try await wait { player.current?.videoID != "b" || !player.isPlaying }
        #expect(player.current?.videoID == (adds ? "c" : "b"))
        #expect(player.isPlaying == adds)
    }

    /// A change to the queue, or the end of the song, called off a Previous whose song was still loading.
    @Test(arguments: [false, true]) func previousStillComes(atTheEnd: Bool) async throws {
        let player = try await makePlayer(["a": 9, "b": 8, "c": 7], wait: ["a": 300])
        player.play(["a", "b", "c"].map(song), startingAt: 1)
        try await hears("b", player)
        if atTheEnd { player.seek(to: 7.9) }
        player.skipToPreviousTrack()
        if !atTheEnd { player.move(fromOffsets: [0], toOffset: 2) }
        try await hears("a", player)
    }

    /// Next at the queue's end waits for Autoplay's songs: they cut off a song picked meanwhile.
    @Test func autoplaysSongsDontCutOffASongPickedMeanwhile() async throws {
        let player = try await makePlayer(["a": 9, "b": 8, "c": 7], radio: { _ in
            try await Task.sleep(for: .milliseconds(600))
            return Player.RadioSongs(items: [song("c")], more: nil)
        })
        keepingDefaults { player.autoplay = true }
        player.play(["a", "b"].map(song), startingAt: 1)
        try await hears("b", player)
        player.next()
        player.start(0)
        try await wait { player.queue.count == 3 }
        try await hears("a", player)
    }

    // MARK: - Paused, and at a song's end

    /// Next while paused stayed paused, unless the next song was still loading: then the music started. Previous
    /// always started it.
    @Test(arguments: ["next", "next, still loading", "previous"]) func aSkipWhilePausedStaysPaused(_ skip: String) async throws {
        let player = try await makePlayer(["a": 9, "b": 8, "c": 7], wait: ["c": skip == "next" ? 0 : 300])
        player.play(["a", "b", "c"].map(song), startingAt: 1)
        try await hears("b", player)
        if skip == "next" { try await ready(player) }
        player.togglePlay()
        if skip == "previous" { player.skipToPreviousTrack() } else { player.next() }
        try await staysSilent(on: skip == "previous" ? "a" : "c", player)
        player.togglePlay()
        try await hears(skip == "previous" ? "a" : "c", player)
    }

    /// Next at the queue's end waits for Autoplay's songs: they started the music, though it had been paused since.
    @Test func autoplaysSongsComeWhilePaused() async throws {
        let player = try await makePlayer(["a": 9, "b": 8], radio: { _ in
            try await Task.sleep(for: .milliseconds(600))
            return Player.RadioSongs(items: [song("b")], more: nil)
        })
        keepingDefaults { player.autoplay = true }
        player.play([song("a")])
        try await hears("a", player)
        player.next()
        player.togglePlay()
        try await wait { player.queue.count == 2 }
        try await staysSilent(on: "b", player)
    }

    /// Previous, then Pause while its song was loading: if that failed, the second try started the music.
    @Test func previousTriesAgainWhilePaused() async throws {
        let tries = OSAllocatedUnfairLock(initialState: 0)
        let file = try await silence(seconds: 9)
        let player = Player(resolve: { id in
            if id == "a", tries.withLock({ $0 += 1; return $0 }) == 1 {
                try await Task.sleep(for: .milliseconds(300))
                throw YTMError.unplayable("offline")
            }
            return .local(file, duration: 9, loudnessDb: nil)
        })
        player.offersCrossfade = true   // only a fade loads it beforehand, and so tries twice
        player.play(["a", "b"].map(song), startingAt: 1)
        try await hears("b", player)
        player.skipToPreviousTrack()
        player.togglePlay()
        try await wait { tries.withLock { $0 } == 2 }
        #expect(tries.withLock { $0 } == 2)
        try await staysSilent(on: "a", player)
    }

    /// The news that a song had ended came just after a seek back from there, and the next one played.
    @Test func aSeekBackAsTheSongEnds() async throws {
        let player = try await makePlayer(["a": 9, "b": 8])
        keepingDefaults { player.settings.enabled = false }
        player.play(["a", "b"].map(song))
        try await hears("a", player)
        player.seek(to: 2)
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: player.decks[0].currentItem)
        try await hears("a", player)
        #expect(player.position >= 2)
    }

    /// A song's radio starts with the song. From the one fading out, that played it a second time.
    @Test(arguments: [false, true]) func theRadioOfTheSongFadingOut(skipped: Bool) async throws {
        let player = try await makePlayer(["a": 4, "b": 8, "c": 7], radio: { _ in
            Player.RadioSongs(items: ["a", "c"].map(song), more: nil)
        })
        keepingDefaults { player.settings.length = 3 }
        player.play(["a", "b"].map(song))
        try await ready(player)
        if skipped { player.next() } else { try await wait { player.fade != nil } }
        #expect(player.fade != nil && player.current?.videoID == "a")
        await player.playRadio(from: song("a"))
        #expect(player.queue.map(\.videoID) == [skipped ? "b" : "a", "c"] && player.index == 0 && player.isPlaying)
        try await hears(skipped ? "b" : "c", player)   // a, near its end, fades into it
    }

    // MARK: - Repeat

    /// It plays again each time it ends, a play of its own in History each time. Next still goes on, and that one repeats.
    @Test func repeatsOneSong() async throws {
        let plays = OSAllocatedUnfairLock(initialState: 0)
        let player = try await makePlayer(["a": 1, "b": 1.5, "c": 8], report: { _, _ in plays.withLock { $0 += 1 } })
        player.repeats = .one
        player.play(["a", "b", "c"].map(song))
        try await wait { plays.withLock { $0 } == 3 }
        #expect(plays.withLock { $0 } == 3 && player.current?.videoID == "a" && player.isPlaying)
        try await ready(player)
        player.next()
        try await wait { plays.withLock { $0 } == 5 }
        #expect(plays.withLock { $0 } == 5 && player.current?.videoID == "b" && player.isPlaying)
        player.repeats = .off
        try await hears("c", player)
    }

    /// With nothing after it, too, where the music would stop.
    @Test func repeatsTheLastSong() async throws {
        let player = try await makePlayer(["a": 1])
        player.repeats = .one
        player.play([song("a")])
        var rounds = 0, last = 0.0
        try await wait {
            if player.position < last { rounds += 1 }
            last = player.position
            return rounds == 2
        }
        #expect(rounds == 2 && player.isPlaying)
        try await hears("a", player)
    }

    /// It's the song shown that repeats: one that was fading out at its end comes back, one skipped doesn't.
    @Test(arguments: [false, true]) func repeatsTheSongShownMidFade(skipped: Bool) async throws {
        let player = try await makePlayer(["a": 4, "b": 8])
        keepingDefaults { player.settings.length = 3 }
        player.play(["a", "b"].map(song))
        try await ready(player)
        if skipped { player.next() } else { try await wait { player.fade != nil } }
        #expect(player.fade != nil && player.current?.videoID == "a")
        player.repeats = .one
        try await hears(skipped ? "b" : "a", player)
        if !skipped {
            let before = player.position
            try await wait { player.position < before }
            try await hears("a", player)
        }
    }

    // MARK: - Helpers

    /// The song shown is this one, loaded, and nothing plays.
    private func staysSilent(on id: String, _ player: Player) async throws {
        try await wait { player.current?.videoID == id && player.decks.contains { $0.currentItem != nil } }
        try await Task.sleep(for: .milliseconds(500))
        #expect(player.current?.videoID == id && !player.isPlaying)
        #expect(player.decks.allSatisfy { $0.rate == 0 })
    }

    /// The song plays: it's the one shown, its deck's the only one that runs, at full volume, and the playhead moves.
    private func hears(_ id: String, _ player: Player) async throws {
        var last = Double.infinity, runs = false
        try await wait {
            defer { last = player.position }
            let heard = player.decks.filter { $0.rate > 0 }
            runs = player.current?.videoID == id && player.fade == nil && player.isPlaying && player.position > last
                && heard.count == 1 && heard[0].volume == 1
                && abs(heard[0].currentTime().seconds - player.position) < 0.5
            return runs
        }
        let decks = player.decks.map { "rate \($0.rate) volume \($0.volume) at \($0.currentTime().seconds)" }
        #expect(runs, "\(player.current?.videoID ?? "nothing") at \(player.position), playing: \(player.isPlaying), \(decks)")
    }

    /// Both decks have their song: a fade can start.
    private func ready(_ player: Player) async throws {
        try await wait { player.decks.allSatisfy { $0.currentItem != nil } }
    }

    private func wait(for done: () -> Bool) async throws {
        for _ in 0..<200 {
            if done() { return }
            try await Task.sleep(for: .milliseconds(30))
        }
    }

    /// Songs by their length (nil for one that won't load), and how long some take to be found, in milliseconds.
    private func makePlayer(_ lengths: [String: Double?], wait: [String: Int] = [:],
                            radio: Player.Radio? = nil, report: Player.Report? = nil) async throws -> Player {
        var streams: [String: ResolvedStream] = [:]
        for (id, seconds) in lengths {
            let file = if let seconds { try await silence(seconds: seconds) } else { URL(filePath: "/none.mov") }
            var stream = ResolvedStream.local(file, duration: seconds, loudnessDb: nil)
            if report != nil { stream.tracking = PlaybackTracking(playback: file, watchtime: nil) }
            streams[id] = stream
        }
        let songs = streams
        let player = Player(resolve: { id in
            try await Task.sleep(for: .milliseconds(wait[id] ?? 0))
            return songs[id]!
        }, radio: radio, report: report)
        player.offersCrossfade = true
        return player   // at full volume: the files are silent
    }
}

private func song(_ id: String) -> QueueItem { QueueItem(videoID: id, title: id, artist: "") }

/// A song's file with no sound in it: one black picture, shown for `seconds`. It plays by the Mac's own clock, so a Mac
/// without a sound output (CI's) plays it too, and players don't wait for each other as they do for the output.
func silence(seconds: Double) async throws -> URL {
    let file = URL.temporaryDirectory.appending(path: "ytms-silence-\(seconds).mov")
    if FileManager.default.fileExists(atPath: file.path) { return file }
    let made = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
    let writer = try AVAssetWriter(outputURL: made, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.jpeg, AVVideoWidthKey: 16, AVVideoHeightKey: 16
    ])
    let pictures = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input)
    writer.add(input)
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)
    var black: CVPixelBuffer?
    CVPixelBufferCreate(nil, 16, 16, kCVPixelFormatType_32BGRA, nil, &black)
    pictures.append(try #require(black), withPresentationTime: .zero)
    writer.endSession(atSourceTime: CMTime(seconds: seconds, preferredTimescale: 600))
    input.markAsFinished()
    await writer.finishWriting()
    try #require(writer.status == .completed)
    _ = try? FileManager.default.replaceItemAt(file, withItemAt: made)   // another test may have made it meanwhile
    return file
}

/// The player saves its settings as they change: these are put back, for the other tests' players.
@MainActor func keepingDefaults(_ change: () -> Void) {
    let keys = ["autoplay", "crossfade"], saved = keys.map { UserDefaults.standard.object(forKey: $0) }
    change()
    for (key, value) in zip(keys, saved) { UserDefaults.standard.set(value, forKey: key) }
}
