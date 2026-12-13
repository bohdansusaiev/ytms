import Testing
@testable import ytms

struct MiniPlayerSwipeTests {
    @Test func horizontalTravelSelectsTrack() {
        #expect(MiniPlayerSwipe.direction(dx: -40, dy: 8) == .next)
        #expect(MiniPlayerSwipe.direction(dx: 40, dy: -8) == .previous)
        #expect(MiniPlayerSwipe.direction(dx: 35) == nil)
        #expect(MiniPlayerSwipe.direction(dx: 50, dy: 45) == nil)
    }

    @Test func trackpadTravelUsesPhysicalDirection() {
        #expect(MiniPlayerSwipe.fingerDelta(-40, invertedFromDevice: true) == -40)
        #expect(MiniPlayerSwipe.fingerDelta(40, invertedFromDevice: false) == -40)
    }

    @Test func trackpadSwipeLocksToInitialAxis() {
        var horizontal = MiniPlayerSwipe()
        #expect(horizontal.add(dx: 3, dy: 1) == nil)
        #expect(horizontal.add(dx: 4, dy: 1) == 7)
        #expect(horizontal.add(dx: -2, dy: 8) == 5)

        var vertical = MiniPlayerSwipe()
        #expect(vertical.add(dx: 2, dy: 8) == nil)
        #expect(vertical.add(dx: 60, dy: 1) == nil)
    }

    @Test func scrubbingIsRelativeAndClamped() {
        #expect(MiniPlayerSwipe.seekPosition(from: 60, dx: 25, width: 250, duration: 200) == 80)
        #expect(MiniPlayerSwipe.seekPosition(from: 60, dx: -25, width: 250, duration: 200) == 40)
        #expect(MiniPlayerSwipe.seekPosition(from: 60, dx: -250, width: 250, duration: 200) == 0)
        #expect(MiniPlayerSwipe.seekPosition(from: 60, dx: 250, width: 250, duration: 200) == 200)
        #expect(MiniPlayerSwipe.seekPosition(from: 0, dx: 25, width: 250, duration: 0) == nil)
        #expect(MiniPlayerSwipe.seekPosition(from: 0, dx: 25, width: 250, duration: .infinity) == nil)
        #expect(MiniPlayerSwipe.seekPosition(from: 0, dx: 25, width: 0, duration: 200) == nil)
    }
}
