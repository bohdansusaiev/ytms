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

    /// System follows the Mac's accent, except Multicolor, where ytms uses its own violet.
    @Test func multicolorMeansViolet() {
        #expect(AccentChoice.system.tint(macIsMulticolor: true) == AccentChoice.violet.color)
        #expect(AccentChoice.system.tint(macIsMulticolor: false) == nil)
        #expect(AccentChoice.blue.tint(macIsMulticolor: true) == .blue)
    }

    /// Words on the accent are dark where it's the light violet, also when that's what following the Mac comes to.
    @Test func wordsOnTheLightVioletAreDark() {
        for choice in AccentChoice.allCases {
            #expect(!choice.isLight(in: .light, macIsMulticolor: true))
            #expect(choice.isLight(in: .dark, macIsMulticolor: false) == (choice == .violet))
            #expect(choice.isLight(in: .dark, macIsMulticolor: true) == [.violet, .system].contains(choice))
        }
    }

    @Test func notificationSubtitle() {
        var song = QueueItem(videoID: "x", title: "Song", artist: "Artist", album: "Album")
        #expect(SongNotifications.subtitle(song) == "Artist · Album")
        song.album = nil
        #expect(SongNotifications.subtitle(song) == "Artist")
    }

    @MainActor @Test func accessibleAccentTextMeetsWCAGAA() {
        for choice in AccentChoice.allCases {
            for scheme in [ColorScheme.light, .dark] {
                let text = choice.accessibleRGB(for: scheme), row = choice.playingSurface(for: scheme)
                #expect(AccentChoice.contrastRatio(text, row) >= 4.5)
            }
        }
    }
}
