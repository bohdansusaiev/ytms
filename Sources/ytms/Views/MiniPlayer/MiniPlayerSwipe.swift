import Foundation

struct MiniPlayerSwipe {
    enum Direction: Equatable {
        case next, previous

        @MainActor func perform(on player: Player) {
            switch self {
            case .next: player.next()
            case .previous: player.skipToPreviousTrack()
            }
        }
    }

    /// Bridge a committed swipe only while playback is still heading to that queue entry.
    static func pendingCover(_ destination: QueueItem, current: QueueItem?, incoming: QueueItem?) -> QueueItem? {
        guard current?.id != destination.id, incoming?.id == destination.id else { return nil }
        return destination
    }

    enum VerticalDirection: Equatable {
        case up, down
    }

    private var x: CGFloat = 0
    private var y: CGFloat = 0
    private var isHorizontal: Bool?

    /// Returns the accumulated horizontal travel once the gesture commits to that axis.
    /// When `maxTravel` is provided, horizontal accumulation clamps at ±`maxTravel` so reversing
    /// direction immediately moves back without unwinding excess scroll.
    mutating func add(dx: CGFloat, dy: CGFloat, maxTravel: CGFloat? = nil) -> CGFloat? {
        x += dx
        if let maxTravel, maxTravel > 0 {
            x = max(-maxTravel, min(maxTravel, x))
        }
        y += dy
        if isHorizontal == nil, max(abs(x), abs(y)) >= 6 {
            isHorizontal = abs(x) > abs(y)
        }
        return isHorizontal == true ? x : nil
    }

    /// Returns the vertical swipe direction once committed to the vertical axis past threshold.
    var verticalDirection: VerticalDirection? {
        guard isHorizontal == false, abs(y) >= 36, abs(y) >= abs(x) * 1.4 else { return nil }
        return y > 0 ? .down : .up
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
