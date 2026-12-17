import Foundation
import YTMKit

/// Songs saved to a playlist, taken out of one, or found there already, or a queue saved as a new one: what the
/// main window's banner shows.
struct PlaylistChange: Identifiable, Equatable {
    /// `gone`: a page YouTube Music no longer has, named by `playlist`, its cover `art`. `subscribed` and
    /// `unsubscribed` name the artist there.
    enum Kind { case added, removed, alreadyIn, saved, gone, subscribed, unsubscribed }

    let id = UUID()
    let kind: Kind
    /// The banner shows the first one's cover; empty, it shows `art`.
    let songs: [QueueItem]
    let playlist: String
    var art: URL?

    /// Songs that were there already weren't a change, and a saved queue is its own playlist.
    var canUndo: Bool {
        switch kind {
        case .added, .removed, .subscribed, .unsubscribed: true
        case .alreadyIn, .saved, .gone: false
        }
    }

    /// "4 songs", inflected for the language.
    var count: String {
        String(AttributedString(localized: "^[\(songs.count) song](inflect: true)").characters)
    }

    /// "Added to Night Drive", "Added 4 songs to Night Drive", for VoiceOver.
    var announcement: String {
        switch kind {
        case .added where songs.count > 1: String(localized: "Added \(count) to \(playlist)")
        case .added: String(localized: "Added to \(playlist)")
        case .removed where songs.count > 1: String(localized: "Removed \(count) from \(playlist)")
        case .removed: String(localized: "Removed from \(playlist)")
        case .alreadyIn: String(localized: "Already in \(playlist)")
        case .saved: String(localized: "Saved \(count) to \(playlist)")
        case .gone: String(localized: "\(playlist) is no longer on YouTube Music")
        case .subscribed: String(localized: "Subscribed to \(playlist)")
        case .unsubscribed: String(localized: "Unsubscribed from \(playlist)")
        }
    }
}

extension PlaylistChange {
    /// `item` in or out of the library, or an artist subscribed to or not.
    init(library item: ShelfItem, _ isIn: Bool) {
        let art = item.thumbnails.url(atLeast: 120)
        if item.isArtist {
            self.init(kind: isIn ? .subscribed : .unsubscribed, songs: [], playlist: item.title, art: art)
        } else {
            self.init(kind: isIn ? .added : .removed, songs: [], playlist: String(localized: "Library"), art: art)
        }
    }
}
