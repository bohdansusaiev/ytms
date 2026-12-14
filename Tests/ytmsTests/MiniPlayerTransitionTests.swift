import Foundation
import Testing
@testable import ytms

@MainActor
struct MiniPlayerTransitionTests {
    @Test func committedCoverSurvivesDelayedPlaybackButNotAnInterruptedSkip() {
        let old = QueueItem(videoID: "a", title: "", artist: "")
        let target = QueueItem(videoID: "b", title: "", artist: "")
        let duplicate = QueueItem(videoID: "b", title: "", artist: "")
        #expect(MiniPlayerSwipe.pendingCover(target, current: old, incoming: target) == target)
        #expect(MiniPlayerSwipe.pendingCover(target, current: target, incoming: target) == nil)
        #expect(MiniPlayerSwipe.pendingCover(target, current: old, incoming: nil) == nil)
        #expect(MiniPlayerSwipe.pendingCover(target, current: old, incoming: duplicate) == nil)
    }

    @Test func displayBoundsFollowTheHostScreen() {
        let small = MiniPlayerScreenBounds(screenWidth: 1280, visible: .zero)
        #expect(small.minW == 260 && small.maxW == 260)
        let large = MiniPlayerScreenBounds(screenWidth: 3840, visible: .zero)
        #expect(large.minW == 384 && large.maxW == 768)
    }

    @Test func reversingFromLimitDoesNotUnwindExcessTravel() {
        var swipe = MiniPlayerSwipe()
        #expect(swipe.add(dx: -300, dy: 0, maxTravel: 140) == -140)
        #expect(swipe.add(dx: 130, dy: 0, maxTravel: 140) == -10)
    }

    @Test func cancelledWaiterDoesNotCancelSharedFetch() async throws {
        let request = SongRequest<String, Int>()
        var resume: CheckedContinuation<Int, Never>?
        let first = Task {
            try await request.value(for: "a") { await withCheckedContinuation { resume = $0 } }
        }
        while resume == nil { await Task.yield() }
        first.cancel()
        let continuation = try #require(resume)
        Task { @MainActor in continuation.resume(returning: 42) }
        let second = try await request.value(for: "a") { 99 }
        #expect(second == 42)
        _ = try await first.value
    }

    @Test func failureCanBeRetried() async throws {
        let request = SongRequest<String, Int>()
        do {
            _ = try await request.value(for: "a") { throw CancellationError() }
            Issue.record("Expected failure")
        } catch is CancellationError {}
        #expect(try await request.value(for: "a") { 7 } == 7)
    }
}
