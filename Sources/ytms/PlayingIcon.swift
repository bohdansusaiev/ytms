import AppKit

/// What the Dock icon becomes while a song plays: Settings › Appearance.
enum PlayingIcon: String, CaseIterable, Identifiable {
    case playBadge, movingBars, stillBars

    static let key = "playingIcon"
    static func chosen(in defaults: UserDefaults = .standard) -> PlayingIcon {
        defaults.string(forKey: key).flatMap(PlayingIcon.init) ?? .playBadge
    }

    var id: Self { self }
    var title: LocalizedStringResource {
        switch self {
        case .playBadge: "Play badge"
        case .movingBars: "Moving bars"
        case .stillBars: "Y with bars"
        }
    }
    /// From the app bundle, where package.sh puts it: nil unbundled (`swift run`).
    var picture: NSImage? { Bundle.main.image(forResource: "DockIcon-\(rawValue)") }
    /// What the moving bars are drawn on.
    static var ground: NSImage? { Bundle.main.image(forResource: "DockIcon-ground") }
}
