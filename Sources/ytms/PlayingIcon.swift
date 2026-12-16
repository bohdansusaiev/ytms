import AppKit

/// What the Dock icon becomes while a song plays: Settings › Appearance.
enum PlayingIcon: String, CaseIterable, Identifiable {
    case movingBars, stillBars, playBadge

    static let key = "playingIcon"
    static func chosen(in defaults: UserDefaults = .standard) -> PlayingIcon {
        defaults.string(forKey: key).flatMap(PlayingIcon.init) ?? .movingBars
    }

    var id: Self { self }
    var title: LocalizedStringResource {
        switch self {
        case .movingBars: "Moving bars"
        case .stillBars: "Y with bars"
        case .playBadge: "Play badge"
        }
    }
    /// From the app bundle, where package.sh puts it: nil unbundled (`swift run`).
    var picture: NSImage? { Bundle.main.image(forResource: "DockIcon-\(rawValue)") }
}
