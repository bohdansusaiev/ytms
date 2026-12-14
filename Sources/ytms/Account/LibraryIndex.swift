import CryptoKit
import Foundation
import Observation
import YTMKit

/// A complete page sequence per section. Missing and successfully empty are distinct.
@MainActor @Observable
final class LibraryIndex {
    private(set) var sections: [LibrarySection: [ShelfItem]] = [:]
    private(set) var failed: Set<LibrarySection> = []
    /// Prospective save timestamps for items observed arriving after an initial baseline snapshot.
    private(set) var savedDates: [String: Date] = [:]
    private let root: URL
    private var directory: URL?
    private var refreshTask: Task<Void, Never>?
    private let disk = DispatchQueue(label: "ytms.library", qos: .utility)

    init(root: URL = URL.cachesDirectory.appending(path: Bundle.main.bundleIdentifier ?? "ytms-dev")
        .appending(path: "Library")) {
        self.root = root
    }

    private func key(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func reset() {
        refreshTask?.cancel()
        refreshTask = nil
        directory = nil
        sections = [:]
        failed = []
        savedDates = [:]
    }

    func forget(account: String) {
        let folder = root.appending(path: key(account))
        if directory?.deletingLastPathComponent().path == folder.path { reset() }
        disk.async { try? FileManager.default.removeItem(at: folder) }
    }

    private static let indexed: [LibrarySection] = [.songs, .artists, .subscriptions, .albums]

    func restore(_ identity: Identity, restricted: Bool) async {
        reset()
        let folder = root.appending(path: key(identity.account))
            .appending(path: key(identity.pageID ?? "") + (restricted ? "-restricted" : ""))
        directory = folder
        let keys = Self.indexed + [.playlists]
        let (cached, dates): ([LibrarySection: [ShelfItem]], [String: Date]) = await withCheckedContinuation { cont in
            disk.async {
                var result: [LibrarySection: [ShelfItem]] = [:]
                for section in keys {
                    let url = folder.appending(path: section.rawValue)
                    guard let data = try? Data(contentsOf: url) else { continue }
                    result[section] = try? JSONDecoder().decode([ShelfItem].self, from: data)
                }
                let datesURL = folder.appending(path: "saved-dates.json")
                let storedDates = (try? Data(contentsOf: datesURL))
                    .flatMap { try? JSONDecoder().decode([String: Date].self, from: $0) } ?? [:]
                cont.resume(returning: (result, storedDates))
            }
        }
        guard !Task.isCancelled, directory == folder else { return }
        sections.merge(cached) { current, _ in current }
        savedDates.merge(dates) { current, _ in current }
    }

    func replace(_ section: LibrarySection, with items: [ShelfItem], at now: Date = .now) {
        guard let directory else { return }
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
        sections[section] = unique
        let datesSnapshot = datesChanged ? savedDates : nil
        disk.async {
            let url = directory.appending(path: section.rawValue)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? JSONEncoder().encode(unique).write(to: url, options: .atomic)
            if let datesSnapshot {
                let datesURL = directory.appending(path: "saved-dates.json")
                try? JSONEncoder().encode(datesSnapshot).write(to: datesURL, options: .atomic)
            }
        }
    }

    /// Playlists are already loaded by the sidebar. Keep the remaining requests off its critical path.
    @discardableResult
    func refresh(load: @escaping @Sendable (LibrarySection) async throws -> [ShelfItem] = {
        try await ytm.libraryItems($0)
    }) -> Task<Void, Never> {
        refreshTask?.cancel()
        let task = Task {
            for section in Self.indexed {
                guard !Task.isCancelled, directory != nil else { return }
                do {
                    let items = try await load(section)
                    guard !Task.isCancelled else { return }
                    replace(section, with: items)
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

extension LibraryIndex {
    func artists(subscribed: Bool = false, saved: Bool = false) -> [ShelfItem] {
        let library = sections[.artists] ?? []
        let following = sections[.subscriptions] ?? []
        if subscribed && saved {
            let ids = Set(following.map(\.id))
            return library.filter { ids.contains($0.id) }
        }
        if subscribed { return following }
        if saved { return library }
        return (library + following).uniqued(by: \.id)
    }

    func albums(saved: Bool = false) -> [ShelfItem] {
        var albums = sections[.albums] ?? []
        guard !saved else { return albums }
        var seen = Set(albums.map(\.id))
        for item in sections[.songs] ?? [] {
            guard let song = item.track, let album = song.album, let id = album.browseID,
                  seen.insert("a" + id).inserted else { continue }
            albums.append(.album(AlbumCard(browseID: id, title: album.name, subtitle: item.subtitle,
                                           artists: song.artists, thumbnails: song.thumbnails,
                                           isExplicit: song.isExplicit)))
        }
        return albums
    }

    var searchable: [ShelfItem] {
        (sections[.playlists] ?? []) + artists() + albums() + (sections[.songs] ?? [])
    }
}

/// Pure filtering and sort-visibility helpers for Library › Artists and Albums.
enum LibraryFilter {
    static func artists(saved: [ShelfItem], subscribed: [ShelfItem],
                        onlySubscribed: Bool, onlySaved: Bool) -> [ShelfItem] {
        if onlySubscribed && onlySaved {
            let ids = Set(subscribed.map(\.id))
            return saved.filter { ids.contains($0.id) }
        }
        if onlySubscribed { return subscribed }
        if onlySaved { return saved }
        return (saved + subscribed).uniqued(by: \.id)
    }

    static func albums(saved: [ShelfItem], songs: [ShelfItem], onlySaved: Bool) -> [ShelfItem] {
        guard !onlySaved else { return saved }
        var result = saved
        var seen = Set(saved.map(\.id))
        for item in songs {
            guard let song = item.track, let album = song.album, let id = album.browseID,
                  seen.insert("a" + id).inserted else { continue }
            result.append(.album(AlbumCard(browseID: id, title: album.name, subtitle: item.subtitle,
                                           artists: song.artists, thumbnails: song.thumbnails,
                                           isExplicit: song.isExplicit)))
        }
        return result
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
            LibraryDateGroup(id: entry.day.formatted(.iso8601.year().month().day()),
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
