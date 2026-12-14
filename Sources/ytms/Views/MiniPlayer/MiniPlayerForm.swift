import CoreGraphics

/// The mini player's three shapes, from its ⋯ menu: the cover alone, the cover with Up Next or the
/// lyrics under it, or a strip for a corner of the screen.
enum MiniPlayerForm: String, CaseIterable, Identifiable {
    case cover, coverWithPanel, strip

    var id: Self { self }

    var title: String {
        switch self {
        case .cover: "Cover"
        case .coverWithPanel: "Cover with Up Next & Lyrics"
        case .strip: "Strip"
        }
    }

    /// The window's size.
    var size: CGSize {
        switch self {
        case .cover: CGSize(width: 280, height: 280)
        case .coverWithPanel: CGSize(width: 280, height: 540)
        case .strip: CGSize(width: 360, height: 60)
        }
    }

    /// Next larger form on swipe down: strip → cover → coverWithPanel.
    var expanded: MiniPlayerForm? {
        switch self {
        case .strip: .cover
        case .cover: .coverWithPanel
        case .coverWithPanel: nil
        }
    }

    /// Next smaller form on swipe up: coverWithPanel → cover → strip.
    var collapsed: MiniPlayerForm? {
        switch self {
        case .coverWithPanel: .cover
        case .cover: .strip
        case .strip: nil
        }
    }
}
