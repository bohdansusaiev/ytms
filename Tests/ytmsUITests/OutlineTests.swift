import AppKit
import Testing
@testable import TestSupport
@testable import ytms

/// Every page as VoiceOver would read it, against the text in Outlines/. A button gone, renamed or moved shows as a
/// line that changed. When it was meant to: `YTMS_RECORD=1 swift test --filter outline`, and commit what changed.
extension WindowTests {
    static let small = FakeYouTube.Library(
        playlists: (1...6).map { .init(id: "VLPL\($0)", title: "Playlist \($0)", subtitle: "Owner • \($0 * 2) songs") },
        songs: (1...5).map(song), liked: (3...9).map(song),
        albums: (1...4).map { .init(id: "MPREb_\($0)", title: "Album \($0)", subtitle: "Artist • 200\($0)") },
        artists: (1...3).map { .init(id: "UC\($0)", title: "Artist \($0)", subtitle: "\($0 * 2) songs") })

    nonisolated private static func song(_ n: Int) -> FakeYouTube.Song {
        .init(id: "song\(n)", title: "Song \(n)", artist: "Artist \(n % 2)", album: "Album", length: "3:0\(n)")
    }

    @Test func outlineOfTheBarAndSidebar() async throws {
        try await TestWindow.with(Self.small) { ytms in
            try await ytms.open("albums")
            expectOutline("window", try await ytms.elements)
            try await ytms.ask(["upNext": true])
            try await ytms.press("Song 1", on: "songs")
            expectOutline("window-playing", try await ytms.elements)
        }
    }

    /// The player in each of its places, with a song in it: its controls, in a wide window and a narrow one.
    @Test(arguments: PlayerStyle.allCases) func outlineOfThePlayer(style: PlayerStyle) async throws {
        try await TestWindow.with(Self.small, player: style) { ytms in
            try await ytms.open("songs")
            try await ytms.pageElements.control("Song 1").press()
            try await ytms.open("albums")
            expectOutline("player-\(style)", try await ytms.elements)
            try await ytms.resize(NSSize(width: 980, height: 700))
            expectOutline("player-\(style)-narrow", try await ytms.elements)
        }
    }

    @Test func outlineOfNowPlaying() async throws {
        try await TestWindow.with(Self.small) { ytms in
            try await ytms.press("Song 1", on: "songs")
            try await ytms.press("Open Now Playing")
            expectOutline("now-playing", try await ytms.elements)
        }
    }

    @Test(arguments: libraryPages + otherPages) func outline(page: String) async throws {
        try await TestWindow.with(Self.small) { ytms in
            try await ytms.open(page)
            expectOutline(page, try await ytms.pageElements)
        }
    }

    /// With macOS's Keyboard navigation on, a row's names are links before the pointer gets there: for Tab.
    @Test func outlineWithKeyboardNavigation() async throws {
        try await TestWindow.with(Self.small, tabsEverywhere: true) { ytms in
            try await ytms.open("VLPL1")
            expectOutline("VLPL1-keyboard", try await ytms.pageElements)
        }
    }

    @Test func outlineOfSearch() async throws {
        try await TestWindow.with(Self.small) { ytms in
            try await ytms.ask(["query": "queen"])
            expectOutline("search", try await ytms.pageElements)
        }
    }

    @Test(arguments: ["albums", "playlists", "songs", "history"]) func outlineSignedOut(page: String) async throws {
        try await TestWindow.with(Self.small, signedIn: false) { ytms in
            try await ytms.open(page)
            expectOutline("signed-out-\(page)", try await ytms.elements)
        }
    }

    private func expectOutline(_ name: String, _ element: Element, sourceLocation: SourceLocation = #_sourceLocation) {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Outlines/\(name).txt")
        let lines = element.outline().map { $0.replacing(/GOOD (MORNING|AFTERNOON|EVENING)/, with: "GOOD EVENING") }
        if ProcessInfo.processInfo.environment["YTMS_RECORD"] != nil {
            #expect(throws: Never.self, sourceLocation: sourceLocation) {
                try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: file)
            }
            return
        }
        let before = (try? String(contentsOf: file, encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
        let changes = lines.difference(from: before).map { change in
            switch change {
            case .remove(let line, let text, _): "- \(line + 1): \(text)"
            case .insert(let line, let text, _): "+ \(line + 1): \(text)"
            }
        }
        #expect(changes.isEmpty, "\(name) changed:\n\(changes.joined(separator: "\n"))", sourceLocation: sourceLocation)
    }
}
