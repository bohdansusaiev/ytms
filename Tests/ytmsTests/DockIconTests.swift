import Foundation
import Testing
@testable import ytms

/// The Dock icon while a song plays: which one, and its moving bars.
struct DockIconTests {
    @Test func movingBarsUntilAnotherIsPicked() throws {
        let defaults = try #require(UserDefaults(suiteName: "ytms-tests-\(UUID())"))
        #expect(PlayingIcon.chosen(in: defaults) == .movingBars)
        for icon in PlayingIcon.allCases {
            defaults.set(icon.rawValue, forKey: PlayingIcon.key)
            #expect(PlayingIcon.chosen(in: defaults) == icon)
        }
        defaults.set("gone", forKey: PlayingIcon.key)
        #expect(PlayingIcon.chosen(in: defaults) == .movingBars)
    }

    @Test func barsStayInsideTheMarksHeight() {
        for step in 0..<100 {
            let heights = DockBars.heights(at: Double(step) / 100)
            #expect(heights.count == 3)
            // 116 is a bar's width: any shorter and its round ends would be squashed. 568 is the mark's height.
            #expect(heights.allSatisfy { (116...568).contains($0) })
        }
    }

    @Test func theLoopEndsWhereItStarts() {
        for (start, end) in zip(DockBars.heights(at: 0), DockBars.heights(at: 1)) {
            #expect(abs(start - end) < 0.001)
        }
    }
}
