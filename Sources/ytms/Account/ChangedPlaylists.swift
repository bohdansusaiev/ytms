import Foundation
import YTMKit

/// The playlists songs went in or out of here: first in the sidebar at once, as YouTube Music lists them in its
/// "Recently saved" order. For a minute they stay there over what it lists, which can be behind.
struct ChangedPlaylists {
    /// YouTube Music lists the account's playlists in that order, not by name.
    var listedByChange = false
    /// The last one changed first.
    private var changes: [(id: String, at: Date)] = []

    /// Written out: before Swift 6.4 (CI's is older) the automatic one is as private as `changes`.
    init(listedByChange: Bool = false) { self.listedByChange = listedByChange }

    mutating func changed(_ browseID: String, at now: Date = .now) {
        changes = [(browseID, now)] + changes.filter { $0.id != browseID }
    }

    /// `lists` with those on top.
    func first(in lists: [PlaylistCard], at now: Date = .now) -> [PlaylistCard] {
        guard listedByChange else { return lists }
        let ids = changes.filter { now.timeIntervalSince($0.at) < 60 }.map(\.id)
        return ids.compactMap { id in lists.first { $0.browseID == id } } + lists.filter { !ids.contains($0.browseID) }
    }
}
