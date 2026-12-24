import CoreGraphics
import Testing
@testable import ytms

@MainActor
struct ToolbarLayoutTests {
    @Test func compactToolbarAtMinimumWindowWidth() {
        let windowWidth: CGFloat = 980
        let barWidth = windowWidth - 260 - 24
        let compactFixedWidth: CGFloat = 434

        #expect(barWidth < TopBar.compactThreshold)
        #expect(barWidth - compactFixedWidth >= 240)
    }

    @Test func fullToolbarAtCompactThreshold() {
        let fullFixedWidth: CGFloat = 530

        #expect(TopBar.compactThreshold - fullFixedWidth >= 240)
    }

    @Test func hiddenSidebarExpandsToolbarToFullMode() {
        let windowWidth: CGFloat = 980
        let barWidth = windowWidth - 16 - 16 - TopBar.hiddenSidebarLeadingInset

        #expect(16 + TopBar.hiddenSidebarLeadingInset == 150)
        #expect(barWidth >= TopBar.compactThreshold)
    }

    /// The narrowest window has no sidebar, and as much room for the bar as the narrowest with one.
    @Test func theNarrowestWindowHasRoomForItsBar() {
        let withSidebar = SidebarFitsWindow.roomForSidebar - 260 - 24
        let without = SidebarFitsWindow.minWindowWidth - 16 - 16 - TopBar.hiddenSidebarLeadingInset
        #expect(without >= withSidebar)
    }

    @Test func topBarBackdropCentersOnTrafficLights() {
        #expect(WindowChrome.barHeight == 52)
        #expect(WindowChrome.topInset + WindowChrome.toolbarHeight / 2 == WindowChrome.barHeight / 2)
    }

    @Test func floatingBarProgressScalesProportionallyUpToDoubleMax() {
        #expect(PlayerBar.timelineMaxWidth(for: 600) == 280)
        #expect(PlayerBar.timelineMaxWidth(for: 1000) == 420)
        #expect(PlayerBar.timelineMaxWidth(for: 1500) == 630)
        #expect(PlayerBar.timelineMaxWidth(for: 2200) == 800)
    }
}
