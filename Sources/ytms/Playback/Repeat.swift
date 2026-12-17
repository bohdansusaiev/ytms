/// What plays again: nothing, the queue from its start, or the song that's playing.
enum Repeat: CaseIterable {
    case off, all, one

    var name: String {
        switch self {
        case .off: "Off"
        case .all: "All"
        case .one: "One"
        }
    }

    var symbol: String { self == .one ? "repeat.1" : "repeat" }

    /// What a click on the button goes on to, as in Music: off, all, one, and round again.
    var next: Repeat {
        switch self {
        case .off: .all
        case .all: .one
        case .one: .off
        }
    }
}
