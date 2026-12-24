import CryptoKit
import Foundation
import Observation
import YTMKit

/// A complete page sequence per section. Missing and successfully empty are distinct.
@MainActor @Observable
final class LibraryIndex {
    private(set) var sections: [LibrarySection: [ShelfItem]] = [:] {
        didSet {
            subscribedIDs = Set((sections[.subscriptions] ?? []).compactMap {
                if case .artist(let artist) = $0 { artist.browseID } else { nil }
            })
            savedIDs = Set(((sections[.songs] ?? []) + (sections[.albums] ?? [])).map(\.id))
            searchable = (sections[.playlists] ?? [])
                + LibraryFilter.artists(saved: sections[.artists] ?? [], subscribed: sections[.subscriptions] ?? [])
                + LibraryFilter.albums(saved: sections[.albums] ?? [], songs: sections[.songs] ?? [])
                + (sections[.songs] ?? [])
        }
    }
    /// The artists subscribed to (`UC…`).
    private(set) var subscribedIDs = Set<String>()
    /// The songs and albums saved, by `ShelfItem.id`.
    private(set) var savedIDs = Set<String>()
    /// All of it, for search. Kept, as search asks on every key typed.
    private(set) var searchable: [ShelfItem] = []
    private(set) var failed: Set<LibrarySection> = []
    /// How many changes each section has had here (`set`).
    private(set) var edits: [LibrarySection: Int] = [:]
    /// Prospective save timestamps for items observed arriving after an initial baseline snapshot.
    private(set) var savedDates: [String: Date] = [:]
    /// Nil until it has loaded. In memory only, and the account's own: it goes with it.
    var history: [HistorySection]?
    private var historyLoaded: Date?

    /// For search, at most every five minutes; its own page asks each time (`force`).
    func loadHistory(force: Bool = false) async throws {
        if !force, let historyLoaded, Date.now.timeIntervalSince(historyLoaded) < 300 { return }
        let owner = directory
        let sections = try await ytm.history()
        guard !Task.isCancelled, owner == directory else { return }
        history = sections
        historyLoaded = .now
    }

    private let root: URL
    private var directory: URL?
    /// When each section last came from YouTube Music whole.
    private var loadedDates: [LibrarySection: Date] = [:]
    private var refreshTask: Task<Void, Never>?
    private let disk = DispatchQueue(label: "ytms.library", qos: .utility)
    /// Home's feed, the last one asked for; nil where there's none on this Mac.
    @ObservationIgnored private var home: (owner: HomeFeed.Owner, feed: HomeFeed?)?

    init(root: URL = URL.cachesDirectory.appending(path: Bundle.main.bundleIdentifier ?? "ytms-dev")
        .appending(path: "Library")) {
        self.root = root
    }

    private func key(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// An account's, or one of its channels'; signed out has one too, for Home.
    private func folder(of identity: Identity?, restricted: Bool) -> URL {
        root.appending(path: key(identity?.account ?? ""))
            .appending(path: key(identity?.pageID ?? "") + (restricted ? "-restricted" : ""))
    }

    private func homeURL(_ owner: HomeFeed.Owner) -> URL {
        folder(of: owner.identity, restricted: owner.restricted).appending(path: "home.json")
    }

    /// Home's feed as last read. From disk the first time, there and then: Home opens on it.
    func homeFeed(of owner: HomeFeed.Owner) -> HomeFeed? {
        if let home, home.owner == owner { return home.feed }
        let feed = (try? Data(contentsOf: homeURL(owner)))
            .flatMap { try? JSONDecoder().decode(HomeFeed.self, from: $0) }
        home = (owner, feed)
        return feed
    }

    func keepHome(_ feed: HomeFeed, of owner: HomeFeed.Owner) {
        home = (owner, feed)
        let url = homeURL(owner)
        disk.async {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            try? JSONEncoder().encode(feed).write(to: url, options: .atomic)
        }
    }

    func reset() {
        refreshTask?.cancel()
        refreshTask = nil
        history = nil
        historyLoaded = nil
        directory = nil
        sections = [:]
        failed = []
        savedDates = [:]
        loadedDates = [:]
    }

    func forget(account: String) {
        let folder = root.appending(path: key(account))
        if directory?.deletingLastPathComponent().path == folder.path { reset() }
        if home?.owner.identity?.account == account { home = nil }
        disk.async { try? FileManager.default.removeItem(at: folder) }
    }

    private static let indexed: [LibrarySection] = [.songs, .artists, .subscriptions, .albums]

    private struct Cached: Sendable {
        var items: [LibrarySection: [ShelfItem]] = [:]
        var saved: [String: Date] = [:]
        var loaded: [LibrarySection: Date] = [:]
    }

    func restore(_ identity: Identity, restricted: Bool) async {
        reset()
        let folder = folder(of: identity, restricted: restricted)
        directory = folder
        let keys = Self.indexed + [.playlists]
        let cached: Cached = await withCheckedContinuation { cont in
            disk.async {
                var result = Cached()
                for section in keys {
                    let url = folder.appending(path: section.rawValue)
                    guard let data = try? Data(contentsOf: url),
                          let items = try? JSONDecoder().decode([ShelfItem].self, from: data) else { continue }
                    result.items[section] = items
                    result.loaded[section] = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                        .contentModificationDate
                }
                let datesURL = folder.appending(path: "saved-dates.json")
                result.saved = (try? Data(contentsOf: datesURL))
                    .flatMap { try? JSONDecoder().decode([String: Date].self, from: $0) } ?? [:]
                cont.resume(returning: result)
            }
        }
        guard !Task.isCancelled, directory == folder else { return }
        sections.merge(cached.items) { current, _ in current }
        savedDates.merge(cached.saved) { current, _ in current }
        loadedDates.merge(cached.loaded) { current, _ in current }
    }

    /// Liked Music as last read, for whoever `restore` was for.
    func keptLiked() async -> [Track]? {
        guard let url = directory?.appending(path: "liked.json") else { return nil }
        return await withCheckedContinuation { cont in
            disk.async {
                cont.resume(returning: (try? Data(contentsOf: url))
                    .flatMap { try? JSONDecoder().decode([Track].self, from: $0) })
            }
        }
    }

    func keepLiked(_ tracks: [Track]) {
        guard let directory else { return }
        disk.async {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? JSONEncoder().encode(tracks).write(to: directory.appending(path: "liked.json"), options: .atomic)
        }
    }

    /// `edits`: the section's when these were asked for. A change since then isn't in them: they're left out, and the
    /// next load has it.
    func replace(_ section: LibrarySection, with items: [ShelfItem], asOf edits: Int?, at now: Date = .now) {
        guard let directory, edits == self.edits[section] else { return }
        failed.remove(section)
        let unique = items.uniqued(by: \.id)
        var datesChanged = false
        if let previous = sections[section] {
            let known = Set(previous.map(\.id))
            for item in unique where !known.contains(item.id) && savedDates[item.id] == nil {
                savedDates[item.id] = now
                datesChanged = true
            }
        }
        if sections[section] != unique { sections[section] = unique }   // the same again draws nothing
        loadedDates[section] = now
        write(unique, to: section, in: directory, dates: datesChanged, whole: true)
    }

    /// Something taken out of its section: the library's own copy of it, where it was, and when it was saved, if known.
    struct Place {
        let item: ShelfItem
        let index: Int
        var savedAt: Date?
    }

    /// Puts one thing in its section (first, or back in its `place`) or takes it out, without asking YouTube Music for
    /// the whole library again. Out, it returns its place; nil if there was nothing to do.
    @discardableResult
    func set(_ item: ShelfItem, in section: LibrarySection, _ isIn: Bool, at place: Place? = nil) -> Place? {
        guard let directory, var items = sections[section] else { return nil }
        let index = items.firstIndex { $0.id == item.id }
        guard isIn == (index == nil) else { return nil }
        var was: Place?
        if let index {
            was = Place(item: items.remove(at: index), index: index, savedAt: savedDates.removeValue(forKey: item.id))
        } else {
            items.insert(item, at: min(place?.index ?? 0, items.count))
            savedDates[item.id] = place == nil ? .now : place?.savedAt
        }
        sections[section] = items
        edits[section, default: 0] += 1
        write(items, to: section, in: directory, dates: true, whole: false)
        return was
    }

    /// `whole`: as YouTube Music has it. With a change of ours that may never have got there (ytms quit), the file is
    /// dated long ago, so the next launch loads the section again.
    private func write(_ items: [ShelfItem], to section: LibrarySection, in directory: URL, dates: Bool, whole: Bool) {
        let datesSnapshot = dates ? savedDates : nil
        disk.async {
            let url = directory.appending(path: section.rawValue)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? JSONEncoder().encode(items).write(to: url, options: .atomic)
            if !whole {
                try? FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)],
                                                       ofItemAtPath: url.path(percentEncoded: false))
            }
            if let datesSnapshot {
                let datesURL = directory.appending(path: "saved-dates.json")
                try? JSONEncoder().encode(datesSnapshot).write(to: datesURL, options: .atomic)
            }
        }
    }

    /// Playlists are already loaded by the sidebar. Keep the remaining requests off its critical path.
    /// A section loaded within `age` seconds is left as it is: a big library is many pages, and its own page loads it
    /// again whenever it opens.
    @discardableResult
    func refresh(olderThan age: TimeInterval = 0,
                 load: @escaping @Sendable (LibrarySection) async throws -> [ShelfItem] = {
        try await ytm.libraryItems($0)
    }) -> Task<Void, Never> {
        refreshTask?.cancel()
        let task = Task {
            for section in Self.indexed {
                guard !Task.isCancelled, directory != nil else { return }
                if let loaded = loadedDates[section], abs(loaded.timeIntervalSinceNow) < age { continue }
                do {
                    let edits = edits[section]
                    let items = try await load(section)
                    guard !Task.isCancelled else { return }
                    replace(section, with: items, asOf: edits)
                } catch {
                    guard !Task.isCancelled else { return }
                    failed.insert(section)
                }
            }
        }
        refreshTask = task
        return task
    }
}

/// Pure filtering and sort-visibility helpers for Library › Artists and Albums.
enum LibraryFilter {
    static func artists(saved: [ShelfItem], subscribed: [ShelfItem], onlySubscribed: Bool = false,
                        onlySaved: Bool = false, sortTitle: String? = nil) -> [ShelfItem] {
        var result = saved
        if onlySubscribed {
            let ids = Set(subscribed.map(\.id))
            result.removeAll { !ids.contains($0.id) }
        }
        guard !onlySaved else { return result }
        return sorted((result + subscribed).uniqued(by: \.id), by: sortTitle)
    }

    static func albums(saved: [ShelfItem], songs: [ShelfItem], onlySaved: Bool = false,
                       sortTitle: String? = nil) -> [ShelfItem] {
        guard !onlySaved else { return saved }
        var result = saved
        var seen = Set(saved.map(\.id))
        for item in songs {
            guard let album = item.track?.albumItem, seen.insert(album.id).inserted else { continue }
            result.append(album)
        }
        return sorted(result, by: sortTitle)
    }

    /// YouTube Music sorted only what's saved, so A to Z is done again over the lot. What the other orders go by (when
    /// it was saved, how many songs) only it knows: there the rest comes after.
    static func sorted(_ items: [ShelfItem], by sortTitle: String?) -> [ShelfItem] {
        let order: ComparisonResult
        switch sortTitle?.lowercased() {
        case "a to z": order = .orderedAscending
        case "z to a": order = .orderedDescending
        default: return items
        }
        return items.sorted { $0.title.localizedStandardCompare($1.title) == order }
    }

    static func showsArtistSongCount(for sortTitle: String?) -> Bool {
        sortTitle?.localizedCaseInsensitiveCompare("Most songs") == .orderedSame
    }

    static func allowsDateGrouping(for sortTitle: String?) -> Bool {
        sortTitle?.localizedCaseInsensitiveCompare("Recently saved") == .orderedSame
    }
}

/// Groups library items by prospectively recorded save day, placing undated items under "Earlier".
struct LibraryDateGroup: Identifiable, Equatable {
    let id: String
    let title: String
    let items: [ShelfItem]

    static func grouped(_ items: [ShelfItem], dates: [String: Date], now: Date = .now,
                        calendar: Calendar = .current) -> [LibraryDateGroup] {
        var dated: [(day: Date, items: [ShelfItem])] = []
        var indexByDay: [Date: Int] = [:]
        var earlier: [ShelfItem] = []

        for item in items {
            if let date = dates[item.id] {
                let day = calendar.startOfDay(for: date)
                if let idx = indexByDay[day] {
                    dated[idx].items.append(item)
                } else {
                    indexByDay[day] = dated.count
                    dated.append((day, [item]))
                }
            } else {
                earlier.append(item)
            }
        }

        dated.sort { $0.day > $1.day }
        var groups = dated.map { entry in
            LibraryDateGroup(id: entry.day.ISO8601Format(),   // with its time: two can start on one date in GMT
                             title: dayTitle(entry.day, now: now, calendar: calendar),
                             items: entry.items)
        }
        if !earlier.isEmpty {
            groups.append(LibraryDateGroup(id: "earlier", title: String(localized: "Earlier"), items: earlier))
        }
        return groups
    }

    private static func dayTitle(_ day: Date, now: Date, calendar: Calendar) -> String {
        let today = calendar.startOfDay(for: now)
        if calendar.isDate(day, inSameDayAs: today) { return String(localized: "Today") }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
           calendar.isDate(day, inSameDayAs: yesterday) {
            return String(localized: "Yesterday")
        }
        return day.formatted(date: .abbreviated, time: .omitted)
    }
}
