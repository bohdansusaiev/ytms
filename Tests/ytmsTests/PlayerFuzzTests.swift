import AVFoundation
import Testing
@testable import TestSupport
import YTMKit
@testable import ytms

/// What people do to the player, in any order and at any moment of a crossfade or a load, on real decks playing
/// silent files made here. Whatever they do, the queue is the one they made, and the song shown is the one heard.
@MainActor
struct PlayerFuzzTests {
    private static var playing = 0

    @Test(arguments: Fuzz.seeds(16))
    func theSongShownIsTheSongHeard(seed: UInt64) async throws {
        // With hundreds at once, the main actor falls behind the clocks.
        while Self.playing >= 16 { try await Task.sleep(for: .milliseconds(50)) }
        Self.playing += 1
        defer { Self.playing -= 1 }
        let listener = try await Listener(seed: seed)
        defer { listener.leave() }
        try await listener.listen()
    }
}

/// A rule that didn't hold: which, what had been done by then, and how the player stands.
private struct Broken: Error, CustomStringConvertible { let description: String }

/// Someone at the controls for a few seconds, who knows what they should be hearing.
@MainActor private final class Listener {
    /// A song as YouTube has it: how long it takes to answer, and whether it plays at all.
    private struct Song {
        enum Kind { case plays, isRefused, wontLoad }
        var file: URL, seconds: Double, wait: Int, kind: Kind
    }
    /// The player as it was when last looked at.
    private struct Seen {
        var current: QueueItem?, index: Int?, position = 0.0, clock = 0.0, isPlaying = false
        var queue: [QueueItem] = [], at = Date.now
    }

    private let player: Player
    private let songs: [String: Song]
    private let noRadio: Bool
    private var fuzz: Fuzz
    private var log: [String] = []
    private var seen = Seen()
    /// The song a skip is on its way to, and whether one is (at the queue's end, Autoplay's song isn't known yet).
    private var wanted: QueueItem.ID?
    private var skips = false
    /// The song that was playing when a radio wouldn't start, which says so.
    private var complained: QueueItem.ID?
    /// Pause was pressed, and nothing since that plays: Play, a song picked, a time in a comment.
    private var isPaused = false
    /// Since when a deck has run though the music's paused.
    private var runsOn: Date?
    /// The queue before Shuffle.
    private var ordered: [QueueItem.ID] = []

    init(seed: UInt64) async throws {
        var fuzz = Fuzz(seed: seed)
        var made: [String: Song] = [:]
        // Each its own length, so the length shown says which song's clock it is.
        for (n, seconds) in stride(from: 1.0, to: 5, by: 0.25).shuffled(using: &fuzz).enumerated() {
            let kind: Song.Kind = n == 0 ? .isRefused : n == 1 ? .wontLoad : .plays
            let file = kind == .plays ? try await silence(seconds: seconds) : URL(filePath: "/none.mov")
            made["s\(n)"] = Song(file: file, seconds: seconds, wait: fuzz.pick([0, 20, 100, 300]), kind: kind)
        }
        let songs = made
        self.songs = songs
        let wait = fuzz.pick([0, 50, 400]), noRadio = fuzz.chance(20), silentEdges = fuzz.chance(50)
        self.noRadio = noRadio
        player = Player(resolve: { id in
            let song = songs[id]!
            try await Task.sleep(for: .milliseconds(song.wait))
            guard song.kind != .isRefused else { throw YTMError.unplayable(id) }
            return .local(song.file, duration: song.seconds, loudnessDb: nil)
        }, radio: { from in
            try await Task.sleep(for: .milliseconds(wait))
            if noRadio { throw YTMError.unplayable("radio") }
            let page = switch from { case .song: 0; case .more(let page): Int(page)! }
            let ids = (0..<4).map { "s\((page * 4 + $0) % songs.count)" }
            return Player.RadioSongs(items: ids.map(item), more: page < 3 ? "\(page + 1)" : nil)
        }, musicEdge: { stream, atEnd in
            silentEdges ? (atEnd ? stream.duration.map { $0 - 0.3 } : 0.3) : nil
        })
        self.fuzz = fuzz
        keepingDefaults { player.autoplay = self.fuzz.chance(50) }
    }

    /// Nothing plays on.
    func leave() { if player.isPlaying { player.togglePlay() } }

    func listen() async throws {
        try begin()
        for _ in 0..<5 {
            for _ in 0..<fuzz.int(1...7) {
                try await act()
                try look(acted: true)
                if fuzz.chance(60) { try await wait(fuzz.pick([20, 60, 150, 400])) }
            }
            try await settle()
        }
    }

    // MARK: - What people do

    private func begin() throws {
        let items = newSongs(3...8)
        switch fuzz.int(1...4) {
        case 1:
            note("opened on last time's queue")
            player.restore(SavedQueue(items: items, index: fuzz.int(0...items.count - 1), position: 0.5, source: nil))
            ordered = items.map(\.id)
        case 2: try edit("Add to Queue, empty", { _, _ in items }, by: { player.addToQueue(items) })
        default: play(items)
        }
        try look(acted: true)
    }

    private func act() async throws {
        let count = player.queue.count
        switch fuzz.int(1...30) {
        case 1: play(newSongs(1...8))
        case 2:
            let n = fuzz.int(0...count - 1), item = player.queue[n]
            note("picked \(n)")
            player.start(n)
            isPaused = false
            arrive()
            try rule(player.current?.id == item.id, "the song picked plays")
        case 3...6: try next()
        case 7...8: try previous(restarts: true) { player.previous() }
        case 9: try previous(restarts: false) { player.skipToPreviousTrack() }
        case 10...11: try seek(to: Double(fuzz.int(0...100)) / 100 * length(player.current), by: player.seek)
        case 12...14: try seek(to: length(player.current) - 0.5, by: player.seek)   // so songs end while we listen
        case 15...16:
            note(player.isPlaying ? "Pause" : "Play")
            let was = player.isPlaying, ends = isEnding
            player.togglePlay()
            skips = skips || ends
            isPaused = was
            try rule(player.isPlaying != was, "Play and Pause do as they say")
        case 17:
            let repeats = fuzz.pick(Repeat.allCases)
            note("repeat \(repeats)")
            player.repeats = repeats
        case 18: crossfade()
        case 19: await playRadio()
        case 20:
            try seek(to: Double(fuzz.int(0...4)) / 4 * length(player.current), by: player.play(at:))
            isPaused = false
            try rule(player.isPlaying, "a time in a comment plays")
        default: try editQueue(count)
        }
    }

    private func play(_ items: [QueueItem]) {
        let n = fuzz.int(0...items.count - 1)
        note("play \(names(items)) from \(n)")
        ordered = items.map(\.id)
        player.play(items, startingAt: n)
        isPaused = false
        arrive()
    }

    private func next() throws {
        let target = player.fade.map { player.queue[$0.to] } ?? player.upNext
        note("Next")
        player.next()
        skips = true
        wanted = target?.id ?? wanted   // nothing's next: a Previous on its way still comes
        let onTheWay = player.fade.map { player.queue[$0.to] } ?? player.current
        try rule(target == nil || onTheWay?.id == target?.id, "Next goes to the next song")
        if player.current?.id == wanted { arrive() }
    }

    private func previous(restarts: Bool, by skip: () -> Void) throws {
        let position = player.position, index = player.index ?? 0, shown = player.current
        let fades = player.fade != nil, ends = isEnding
        note(restarts ? "Previous" : "Previous, by a swipe")
        skip()
        guard index > 0, !(restarts && position > 3) else {
            if fades { arrive() }   // as in `seek`
            skips = skips || ends
            return try rule(player.current?.id == shown?.id && player.position == 0, "the song starts over")
        }
        skips = true
        wanted = player.queue[index - 1].id
        if player.current?.id == wanted { arrive() }
    }

    private func seek(to seconds: Double, by seek: (Double) -> Void) throws {
        let shown = player.current?.id, fades = player.fade != nil, ends = isEnding
        note("seek to \(seconds)")
        seek(seconds)
        if fades { arrive() }   // a skip that was fading: the song sought in is the one wanted now
        skips = skips || ends
        try rule(player.current?.id == shown && player.position == seconds, "a seek goes to its time in the song shown")
    }

    private func crossfade() {
        var settings = CrossfadeSettings()
        settings.enabled = fuzz.chance(70)
        settings.length = fuzz.pick([0.3, 1, 2, 6])
        settings.quickFadeOnSkip = fuzz.chance(70)
        settings.start = fuzz.pick(FadeStart.allCases)
        note("crossfade \(settings.enabled ? settings.length : 0), quick \(settings.quickFadeOnSkip)")
        keepingDefaults { player.settings = settings }
    }

    private func playRadio() async {
        let seed = fuzz.chance(50) ? player.current ?? item("s3") : item("s3")
        note("\(seed.videoID)'s radio")
        let goesOn = player.current?.videoID == seed.videoID && player.resolvingPrevious == nil
        await player.playRadio(from: seed)
        if noRadio {
            complained = player.current?.id
            if player.current?.id == wanted { arrive() }
        } else {
            ordered = []   // its songs come in a page at a time
            // A new queue plays: also where the song it was asked for was passed over meanwhile.
            if !goesOn || isRefused(seed) { isPaused = false }
            arrive()
        }
    }

    // MARK: - What people do to the queue

    private func editQueue(_ count: Int) throws {
        switch fuzz.int(1...14) {
        case 1...2:
            let from = fuzz.int(0...count - 1), to = fuzz.int(0...count)
            try edit("move \(from) to \(to)", { queue, _ in
                var queue = queue
                queue.move(fromOffsets: [from], toOffset: to)
                return queue
            }, by: { player.move(fromOffsets: [from], toOffset: to) })
        case 3...4:
            let gone = IndexSet((0..<count).filter { _ in fuzz.chance(30) })
            try edit("remove \(Array(gone))", { queue, playing in
                queue.enumerated().filter { !gone.contains($0.offset) || $0.offset == playing }.map(\.element)
            }, by: { player.remove(atOffsets: gone) })
        case 5:
            let item = newSongs(1...1)[0], at = fuzz.int(0...count)
            try edit("insert \(item.videoID) at \(at)", { queue, playing in
                var queue = queue
                queue.insert(item, at: max(at, playing + 1))
                return queue
            }, by: { player.insert(item, at: at) })
        case 6...7:
            let items = newSongs(1...3)
            try edit("Play Next \(names(items))", { queue, playing in
                queue[...playing] + items + queue[(playing + 1)...]
            }, by: { player.playNext(items) })
        case 8...9:
            let items = newSongs(1...3)
            try edit("Add to Queue \(names(items))", { queue, playing in
                let at = queue.indices.first { $0 > playing && queue[$0].isAutoplay } ?? queue.count
                return queue[..<at] + items + queue[at...]
            }, by: { player.addToQueue(items) })
        case 10: try edit("Clear Queue", { Array($0[...$1]) }, by: { player.clearUpcoming() })
        case 11...12: try shuffle()
        case 13:
            guard player.autoplay else { return turn("autoplay", true) { player.autoplay = $0 } }
            try edit("autoplay off", { queue, playing in
                queue.enumerated().filter { $0.offset <= playing || !$0.element.isAutoplay }.map(\.element)
            }, by: { keepingDefaults { player.autoplay = false } })
        default:
            let items = newSongs(1...6)
            try edit("an artist's radio \(names(items))", inOrder: !player.isShuffled, { queue, playing in
                [queue[playing]] + items.filter { $0.videoID != queue[playing].videoID }
            }, by: { player.playAfterCurrent(items, from: "Radio") })
            ordered = []
        }
    }

    private func shuffle() throws {
        if player.isShuffled {
            let before = ordered
            try edit("shuffle off", inOrder: false, { queue, _ in queue }, by: { player.isShuffled = false })
            let after = player.queue.map(\.id).filter(Set(before).contains)
            try rule(after == before.filter(Set(after).contains), "the order from before Shuffle is back")
        } else {
            ordered = player.queue.map(\.id)
            let heard = Set(player.queue[...(shownIndex ?? 0)].map(\.id))
            try edit("shuffle on", inOrder: false, { queue, _ in queue }, by: { player.isShuffled = true })
            try rule(Set(player.queue[...(player.index ?? 0)].map(\.id)) == heard, "Shuffle is of what's to come")
        }
    }

    /// The queue's song that's playing, mid-fade the one coming in: the one an edit keeps.
    private var shownIndex: Int? { player.fade?.to ?? player.index }

    /// A change to the queue makes it `expected` (given the queue and where in it the playing song is), and the
    /// playing song goes on.
    private func edit(_ name: String, inOrder: Bool = true, _ expected: ([QueueItem], Int) -> [QueueItem],
                      by change: () -> Void) throws {
        let playing = shownIndex, queue = player.queue, previous = player.resolvingPrevious
        let song = playing.map { queue[$0] }, want = expected(queue, playing ?? -1).map(\.id)
        note(name)
        change()
        let have = player.queue.map(\.id)
        try rule(inOrder ? have == want : have.sorted() == want.sorted(), "\(name) does that and no more")
        try rule(player.current?.id == song?.id || song == nil && player.index == 0, "the playing song goes on")
        // Where they asked to go is still where they're going.
        let goes = player.resolvingPrevious ?? player.current
        try rule(previous == nil || goes?.id == previous?.id || !have.contains(previous!.id), "Previous still comes")
        if player.current?.id == wanted || wanted.map({ !have.contains($0) }) ?? false { arrive() }
    }

    // MARK: - What should be heard

    /// Passes the time, looking at the player all the while.
    private func wait(_ milliseconds: Int) async throws {
        let until = Date.now.addingTimeInterval(Double(milliseconds) / 1000)
        while Date.now < until {
            try await Task.sleep(for: .milliseconds(15))
            try look()
        }
    }

    /// Whatever was under way is over in a moment: the song that was asked for plays, its clock running.
    private func settle() async throws {
        note("…")
        let until = Date.now.addingTimeInterval(10)
        var missing = ""
        while Date.now < until {
            let id = player.current?.id, position = player.position
            try await wait(60)
            let heard = player.decks.filter { $0.rate > 0 && song(on: $0) == player.current?.videoID }
            missing = if player.fade != nil || player.resolvingPrevious != nil {
                "the skip ends"
            } else if let wanted, wanted != player.current?.id {
                "the song skipped to plays"
            } else if !player.isPlaying {
                ""
            } else if heard.count != 1 || player.current?.id != id || player.position <= position {
                "the clock runs"
            } else if abs(heard[0].currentTime().seconds - player.position) > 0.5 {
                "the clock is the song's"
            } else if heard[0].volume != 1 {   // the files are silent: nobody hears it
                "the song is at full volume"
            } else if player.duration != length(player.current) {
                "the length is the song's"
            } else { "" }
            if missing.isEmpty {
                if wanted != nil { arrive() }
                return
            }
        }
        try rule(false, missing)
    }

    /// What holds at every moment.
    private func look(acted: Bool = false) throws {
        defer {
            seen = Seen(current: player.current, index: player.index, position: player.position, clock: clock,
                        isPlaying: player.isPlaying, queue: player.queue, at: .now)
        }
        let queue = player.queue
        try rule(player.index.map(queue.indices.contains) ?? queue.isEmpty, "the index is in the queue")
        try rule(Set(queue.map(\.id)).count == queue.count, "no song is in the queue twice over")
        guard let current = player.current, let index = player.index else { return }
        try rule(player.position >= 0 && player.position <= length(current) + 0.2, "the playhead is in the song")
        try rule(player.lastError == nil || songs[current.videoID]!.kind != .plays || complained == current.id,
                 "the error is this song's")
        try rule(!isPaused || !player.isPlaying, "paused, the music stays so")
        try lookAtDecks()
        guard !acted, let before = seen.current, let was = seen.index else { return }

        // By itself: only Autoplay adds songs, the clock runs on, and songs follow each other as they end.
        try rule(queue.starts(with: seen.queue) && queue[seen.queue.count...].allSatisfy(\.isAutoplay),
                 "the queue changes only as people say")
        let since = Date.now.timeIntervalSince(seen.at)
        if seen.isPlaying, !player.isPlaying, songs[current.videoID]!.kind == .plays {
            try rule(index == queue.count - 1 && player.repeats == .off
                     && (skips || seen.clock + since + 0.6 > length(current)),
                     "the music stops only at the queue's end")
        } else if current.id == before.id {
            let loops = player.repeats == .all && queue.count == 1, ended = skips && player.position == 0
            let again = player.repeats == .one && (skips || seen.clock + since + 0.6 > length(current))
            try rule(player.position > seen.position - 0.05 || loops || again || ended, "the playhead doesn't jump back")
        } else if current.id != wanted {
            // One YouTube won't play is passed over, for the one after it.
            let wasRefused = isRefused(before)
            try rule(player.repeats != .one || skips || wasRefused, "a song that repeats isn't followed by another")
            try rule(follows(index, was), "a song is followed by the next that plays (\(was) by \(index))")
            // One that's running keeps its length when the setting changes.
            let fade = max(player.settings.enabled ? player.settings.length : 0, player.fade?.length ?? 0)
            // Over already, at the queue's end, it waited for Autoplay's songs.
            let wasOver = !seen.isPlaying && !isPaused
            try rule(skips || wasRefused || wasOver || seen.clock + since + fade + 0.6 > length(before),
                     "a song plays to its end")
            arrive()
        } else {
            arrive()
        }
    }

    private func isRefused(_ item: QueueItem) -> Bool { songs[item.videoID]!.kind == .isRefused }

    /// Whether the song at `index` is the one after that at `was`, but for those YouTube won't play.
    private func follows(_ index: Int, _ was: Int) -> Bool {
        var next = was
        for _ in player.queue {
            next += 1
            if next == player.queue.count, player.repeats == .all { next = 0 }
            guard next < player.queue.count else { return false }
            if next == index { return true }
            guard isRefused(player.queue[next]) else { return false }
        }
        return false
    }

    /// What's heard is the song shown, or in a fade that one and the next.
    private func lookAtDecks() throws {
        for (n, deck) in player.decks.enumerated() where deck.rate > 0 && deck.currentItem?.status == .readyToPlay {
            if player.fade?.fromDeck == n { continue }
            let right = player.fade.map { player.queue[$0.to] } ?? player.current
            if !player.isPlaying {   // a deck paused as it starts can say for a moment that it runs
                let since = runsOn ?? .now
                runsOn = since
                return try rule(Date.now.timeIntervalSince(since) < 0.5, "Pause is silence")
            }
            try rule(song(on: deck) == right?.videoID, "the song heard is the one shown")
        }
        runsOn = nil
    }

    private func rule(_ holds: Bool, _ what: String) throws {
        guard !holds else { return }
        let decks = player.decks.map { deck in
            "\(song(on: deck)) \(deck.rate > 0 ? "plays" : "waits") at \(deck.currentTime().seconds)"
        }
        throw Broken(description: """
        not so: \(what)
        done: \(log.joined(separator: " | "))
        queue: \(names(player.queue)), \(player.index.map(String.init) ?? "none") playing: \(player.isPlaying)
        at \(player.position) of \(player.duration), fade: \(player.fade.map { "\($0)" } ?? "none"), \
        error: \(player.lastError ?? "none")
        decks: \(decks.joined(separator: ", "))
        """)
    }

    // MARK: - Little things

    /// So close to its end that the next song may start before anything done now takes effect.
    private var isEnding: Bool { clock > length(player.current) - 0.3 }

    /// Where the playing song really is. The playhead follows it, a tenth of a second later or more.
    private var clock: Double {
        let deck = player.decks.first { $0.rate > 0 && song(on: $0) == player.current?.videoID }
        return max(player.position, deck?.currentTime().seconds ?? 0)
    }

    private func arrive() {
        skips = false
        wanted = nil
    }

    private func note(_ what: String) {
        log.append("\(what) (\(player.index.map(String.init) ?? "-") at \(String(format: "%.2f", player.position)))")
    }

    private func turn(_ what: String, _ on: Bool, by change: (Bool) -> Void) {
        note("\(what) \(on ? "on" : "off")")
        keepingDefaults { change(on) }
    }

    private func newSongs(_ count: ClosedRange<Int>) -> [QueueItem] {
        (0..<fuzz.int(count)).map { _ in
            var item = item("s\(fuzz.int(0...songs.count - 1))")
            item.albumID = fuzz.chance(30) ? "album" : nil
            return item
        }
    }

    private func names(_ items: [QueueItem]) -> String { items.map(\.videoID).joined(separator: " ") }
    private func length(_ item: QueueItem?) -> Double { item.map { songs[$0.videoID]!.seconds } ?? 0 }
    private func song(on deck: AVPlayer) -> String {
        let file = (deck.currentItem?.asset as? AVURLAsset)?.url
        return songs.first { $0.value.file == file }?.key ?? "nothing"
    }
}

/// Its length isn't said, as in some of YouTube's lists: only its own clock can tell it.
private func item(_ id: String) -> QueueItem { QueueItem(videoID: id, title: id, artist: "") }
