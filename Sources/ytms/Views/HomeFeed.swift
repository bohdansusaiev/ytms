import Foundation
import YTMKit

/// Home's feed as last read, kept on this Mac (`LibraryIndex`): Home shows it at once, at launch, in a window opened
/// again or on the way back from another page, and reads it again behind that.
struct HomeFeed: Codable, Sendable {
    /// Whose feed: an account's or one of its channels', or nobody's, in Restricted Mode or not.
    struct Owner: Hashable {
        var identity: Identity?
        var restricted: Bool
    }

    var chips: [MoodChip]
    var shelves: [Shelf]
    var continuation: String?
    var read = Date.now

    /// Under half an hour old: not worth reading again.
    var isFresh: Bool { abs(read.timeIntervalSinceNow) < 30 * 60 }
}
