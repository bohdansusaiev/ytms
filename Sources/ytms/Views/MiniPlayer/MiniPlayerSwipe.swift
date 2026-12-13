import Foundation

struct MiniPlayerSwipe {
    enum Direction: Equatable {
        case next, previous

        @MainActor func perform(on player: Player) {
            switch self {
            case .next: player.next()
            case .previous: player.previous()
            }
        }
    }

    private var x: CGFloat = 0
    private var y: CGFloat = 0
    private var isHorizontal: Bool?

    /// Returns the accumulated horizontal travel once the gesture commits to that axis.
    mutating func add(dx: CGFloat, dy: CGFloat) -> CGFloat? {
        x += dx
        y += dy
        if isHorizontal == nil, max(abs(x), abs(y)) >= 6 {
            isHorizontal = abs(x) > abs(y)
        }
        return isHorizontal == true ? x : nil
    }

    static func direction(dx: CGFloat, dy: CGFloat = 0) -> Direction? {
        guard abs(dx) >= 36, abs(dx) >= abs(dy) * 1.4 else { return nil }
        return dx < 0 ? .next : .previous
    }

    static func fingerDelta(_ delta: CGFloat, invertedFromDevice: Bool) -> CGFloat {
        invertedFromDevice ? delta : -delta
    }

    static func seekPosition(from position: Double, dx: CGFloat, width: CGFloat, duration: Double) -> Double? {
        guard width > 0, duration > 0, duration.isFinite else { return nil }
        return min(duration, max(0, position + dx / width * duration))
    }
}
