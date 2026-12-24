import AppKit
import Testing
@testable import TestSupport
@testable import ytms

extension WindowTests {
    /// Too narrow for both, the window keeps the page; the sidebar is back with the room, unless it was hidden by hand.
    @Test func theSidebarComesAndGoesWithTheWindowsWidth() async throws {
        let narrow = NSSize(width: 900, height: 700), wide = NSSize(width: 1280, height: 800)
        try await TestWindow.with(Self.small) { ytms in
            try await ytms.open("albums")
            for _ in 0..<2 {
                try await ytms.resize(narrow)
                _ = try await ytms.elements.control("Show Sidebar")
                try await ytms.resize(wide)
                _ = try await ytms.elements.control("Hide Sidebar")
            }
            try await ytms.press("Hide Sidebar")
            try await ytms.resize(narrow)
            try await ytms.resize(wide)
            _ = try await ytms.elements.control("Show Sidebar")
        }
    }
}
