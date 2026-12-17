import Foundation
import SwiftUI
import Testing
@testable import ytms

@MainActor
struct SettingsTests {
    /// Open on › Where I left off: every page, associated values and all, comes back as it was left.
    @Test func lastPageRoundTrips() throws {
        let defaults = try #require(UserDefaults(suiteName: "ytms-tests-\(UUID())"))
        let pages: [SidebarItem] = [.playlists, .liked, .collection("VLPL123"), .artist("UC123"),
                                    .browse("FEmusic_moods_and_genres_category", params: "ggMPOg1"), .browse("FEx", params: nil)]
        defaults.set(LaunchPage.lastPage.rawValue, forKey: LaunchPage.key)
        for page in pages {
            page.remember(in: defaults)
            #expect(SidebarItem.atLaunch(defaults) == page)
        }

        SidebarItem.search.remember(in: defaults)
        #expect(SidebarItem.atLaunch(defaults) == pages.last, "Search isn't kept: its query isn't")

        defaults.set(LaunchPage.home.rawValue, forKey: LaunchPage.key)
        #expect(SidebarItem.atLaunch(defaults) == .home)
    }

    /// System follows the Mac's accent, except Multicolor, where ytms uses its own red.
    @Test func multicolorMeansRed() {
        #expect(AccentChoice.system.tint(macIsMulticolor: true) == .red)
        #expect(AccentChoice.system.tint(macIsMulticolor: false) == nil)
        #expect(AccentChoice.blue.tint(macIsMulticolor: true) == .blue)
    }

    @Test func notificationSubtitle() {
        var song = QueueItem(videoID: "x", title: "Song", artist: "Artist", album: "Album")
        #expect(SongNotifications.subtitle(song) == "Artist · Album")
        song.album = nil
        #expect(SongNotifications.subtitle(song) == "Artist")
    }

    @MainActor @Test func accessibleAccentTextMeetsWCAGAA() {
        let lightSurface = AccentChoice.RGB(r: 0.922, g: 0.922, b: 0.937)
        let darkSurface = AccentChoice.RGB(r: 0.133, g: 0.133, b: 0.157)
        for choice in AccentChoice.allCases {
            #expect(AccentChoice.contrastRatio(choice.accessibleRGB(for: .light), lightSurface) >= 4.5)
            #expect(AccentChoice.contrastRatio(choice.accessibleRGB(for: .dark), darkSurface) >= 4.5)
        }
    }
}
