import Foundation
import Testing
@testable import TestSupport
@testable import YTMKit

/// YouTube Music's answers change without notice. These are the recorded ones with something in them broken: whatever
/// it is, the rest of the page is read, and no list names a thing twice (the app draws the second one blank).
@Suite struct ParserFuzzTests {
    private static let answers: [String: JSON] = {
        let files = Bundle.module.urls(forResourcesWithExtension: "json", subdirectory: "Fixtures") ?? []
        return Dictionary(uniqueKeysWithValues: files.map {
            ($0.deletingPathExtension().lastPathComponent, try! JSON(data: Data(contentsOf: $0)))
        })
    }()
    /// Recorded answers don't change, and neither does what's in them.
    private static let whole = answers.mapValues(read)

    @Test(arguments: Fuzz.seeds(100))
    func aBrokenAnswerIsStillRead(seed: UInt64) {
        var damage = Damage(fuzz: Fuzz(seed: seed))
        for (name, answer) in Self.answers.sorted(by: { $0.key < $1.key }) {
            var broken = answer
            for _ in 0..<damage.fuzz.int(1...20) { broken = damage.somewhere(in: broken) }
            check(Self.read(broken), name)
        }
    }

    @Test(arguments: Fuzz.seeds(100))
    func aBrokenRowIsTheOnlyOneLost(seed: UInt64) throws {
        var damage = Damage(fuzz: Fuzz(seed: seed))
        for (name, answer) in Self.answers.sorted(by: { $0.key < $1.key }) {
            var broken = answer
            damage.rows = 0
            for _ in 0..<40 where damage.rows < 3 { broken = damage.inARow(of: broken) }
            let read = Self.read(broken)
            check(read, name)
            // A radio with a song in it leaves its videos out: all of them, when one is broken into a song.
            for (list, was) in try #require(Self.whole[name]).lists where !list.hasSuffix("radio") {
                let left = read.lists[list]?.joined().count ?? 0, had = was.joined().count
                #expect(left >= had - damage.rows, "\(name): \(damage.rows) broken, \(list) had \(had)")
            }
        }
    }

    private func check(_ read: Read, _ name: String) {
        for (list, shelves) in read.lists {
            let isOnce = shelves.allSatisfy { Set($0).count == $0.count }
            #expect(isOnce, "\(name): \(list) has something twice")
        }
        let long = read.tracks.compactMap(\.duration).filter { !(0..<1e9).contains($0) }
        #expect(long.isEmpty, "\(name): songs that long")
        let areNumbers = read.numbers.allSatisfy { $0.isFinite }
        #expect(areNumbers, "\(name): lyrics at no time, or a stream with no length")
    }

    // MARK: - Reading

    /// What an answer holds for the app's lists.
    private struct Read {
        /// What each row goes by, shelf by shelf.
        var lists: [String: [[String]]] = [:]
        var tracks: [Track] = []
        var numbers: [Double] = []

        mutating func add(_ list: String, _ shelves: [[ShelfItem]]) {
            lists[list] = shelves.map { $0.map(\.id) }
            tracks += shelves.joined().compactMap { if case .track(let track) = $0 { track } else { nil } }
        }

        /// Songs that may be there twice.
        mutating func add(_ list: String, _ songs: [Track]) {
            lists[list] = [songs.indices.map(String.init)]
            tracks += songs
        }
    }

    /// All that reads an answer reads this one, whichever it is: the wrong page is one more broken one.
    private static func read(_ v: JSON) -> Read {
        var read = Read()
        let home = Pages.home(v)
        read.lists["chips"] = [home.chips.map(\.params)]
        read.add("home", home.shelves.map(\.items))
        read.add("more of home", Pages.homeContinuation(v).shelves.map(\.items))
        for filtered in [true, false] {
            let found = Pages.search(v, filtered: filtered)
            read.add("search, filtered: \(filtered)", found.sections.map(\.items))
            read.add("top result, filtered: \(filtered)", [found.topResult.map { [$0] } ?? []])
        }
        read.add("more of a search", Pages.searchContinuation(v).sections.map(\.items))
        let suggested = Pages.searchSuggestions(v)
        read.lists["searches"] = [suggested.queries]
        read.add("hits", [suggested.hits])
        read.add("Explore", Pages.browse(v).shelves.map(\.items))
        read.add("related", Pages.related(v).shelves.map(\.items))
        read.add("an artist", Pages.artist(v)?.shelves.map(\.items) ?? [])
        read.add("songs", Pages.playlist(v).tracks)
        for id in ["MPREb_1", "VLPL1", "MPSP1"] {
            read.add(id, Pages.collection(v, browseID: id)?.tracks ?? [])
        }
        read.lists["suggestions"] = [Pages.suggestions(v).tracks.map(\.videoID)]
        read.add("radio", Pages.radioPage(v).tracks)
        read.add("more of a radio", Pages.radioContinued(v).tracks)
        read.lists["history"] = Pages.history(v).map { $0.items.map(\.id) }
        let library = Pages.library(v)
        read.add("library", [library.items])
        let twoPages = library.items + library.items   // one can come on both
        read.add("playlists", [Pages.playlistCards(twoPages).map { .playlist($0) }])
        for section in [LibrarySection.songs, .albums] { _ = try? Pages.checkedLibrary(v, section: section) }
        read.add("discography", [Pages.discography(v, of: "UC1").items])
        let comments = Pages.comments(v)
        read.lists["comments"] = [comments.comments.map(\.id)]
        for comment in comments.comments { for time in comment.times { _ = comment.text[time.range] } }
        _ = Pages.postedComment(v)
        let lyrics = [Pages.lyrics(v), Pages.timedLyrics(v), Pages.lrclib(v)].compactMap { $0?.lines }.joined()
        let streams = [YTMClient.fileStream(v), YTMClient.hlsStream(v)].compactMap(\.self)
        read.numbers = lyrics.compactMap(\.start) + streams.flatMap { [$0.duration, $0.loudnessDb].compactMap(\.self) }
        _ = (Pages.watchNext(v), Pages.isGone(v), Pages.channel(named: "a", in: v), Pages.albumPlaylistID(v))
        _ = Pages.songLibraryToken(v, videoID: "a", add: true)
        read.lists["channels"] = [YTMClient.accountList(v).channels.map(\.pageID)]
        _ = (YTMClient.accountInfo(v, isPremium: nil), YTMClient.hasPremiumLogo(v), YTMClient.isLoggedOut(v))
        _ = (YTMClient.tracking(v), YTMClient.likeLookup(in: v, "a"), YTMClient.holding(v))
        _ = YTMClient.playabilityError(v["playabilityStatus"])
        return read
    }
}

/// Breaks answers at random places, as deep in them as it happens to go.
private struct Damage {
    var fuzz: Fuzz
    /// How many rows `inARow` broke.
    var rows = 0

    private static let rowKeys: Set = [
        "musicResponsiveListItemRenderer", "musicTwoRowItemRenderer", "musicNavigationButtonRenderer",
        "musicMultiRowListItemRenderer", "playlistPanelVideoRenderer", "commentThreadRenderer",
    ]
    private static let junk: [JSON] = [
        .null, true, false, 0, -1, 7, .number(1e300), "", " ", "junk", "-1", "nan", "//", "1:02:03", "4 hr 5 min",
        "18446744073709551615:00", "nan min", "[nan:nan] la\n[99:99.99] la", "👩‍👩‍👧 é\u{0}", [], [:], [.null],
    ]

    /// Near the top a break takes the whole page, so most are further in, and at lists.
    mutating func somewhere(in v: JSON, depth: Int = 0) -> JSON {
        fuzz.chance(v.array.isEmpty ? depth : depth * 3) ? damaged(v) : inside(v, depth: depth)
    }

    mutating func inARow(of v: JSON) -> JSON { inside(v, depth: nil) }

    /// In one of what `v` holds; with no depth, only once that's in a row.
    private mutating func inside(_ v: JSON, depth: Int?) -> JSON {
        switch v {
        case .array(var list) where !list.isEmpty:
            let n = fuzz.int(0...list.count - 1)
            list[n] = depth.map { somewhere(in: list[n], depth: $0 + 1) } ?? inARow(of: list[n])
            return .array(list)
        case .object(var object) where !object.isEmpty:
            let key = fuzz.pick(object.keys.sorted()), isRow = depth == nil && Self.rowKeys.contains(key)
            if isRow { rows += 1 }
            let within = isRow ? 20 : depth.map { $0 + 1 }
            object[key] = within.map { somewhere(in: object[key]!, depth: $0) } ?? inARow(of: object[key]!)
            return .object(object)
        default: return depth == nil ? v : damaged(v)
        }
    }

    private mutating func damaged(_ v: JSON) -> JSON {
        guard fuzz.chance(70) else { return fuzz.pick(Self.junk) }
        switch v {
        case .array(var list) where !list.isEmpty:
            switch fuzz.int(1...5) {
            case 1, 5: list.insert(fuzz.pick(list), at: fuzz.int(0...list.count))
            case 2: list.shuffle(using: &fuzz)
            case 3: list = Array(list.prefix(fuzz.int(0...list.count)))
            default: list.remove(at: fuzz.int(0...list.count - 1))
            }
            return .array(list)
        case .object(var object) where !object.isEmpty:
            object[fuzz.pick(object.keys.sorted())] = nil
            return .object(object)
        case .string(let words): return .string(String(words.prefix(fuzz.int(0...words.count))))
        case .number(let n): return fuzz.chance(50) ? .string("\(n)") : .number(-n)
        default: return fuzz.pick(Self.junk)
        }
    }
}
