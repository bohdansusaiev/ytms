import AppKit
import Testing
@testable import TestSupport
@testable import ytms

/// A list of songs under the pointer.
extension WindowTests {
    /// The mouse's own click on the title of that song; whether music plays right after it.
    private func click(_ song: String, count: Int = 1, in ytms: TestWindow) async throws -> Bool {
        ytms.window.alphaValue = 0   // only a window on screen gets clicks: unseen, behind all the others
        ytms.window.orderBack(nil)
        let row = try #require(try await ytms.pageElements.all.first { $0.role == "Button" && $0.label.hasSuffix(song) })
        let at = ytms.window.convertPoint(fromScreen: NSPoint(x: row.frame.midX, y: row.frame.midY))
        // The app's own queue isn't running here, so the event it's at, with the click's count, is said to be this one.
        let asked = try #require(class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.currentEvent)))
        let current = Current()
        let answer: @convention(block) (AnyObject) -> NSEvent? = { _ in current.event }
        let before = method_setImplementation(asked, imp_implementationWithBlock(answer))
        defer { method_setImplementation(asked, before) }
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(
                with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: ytms.window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1))
            current.event = event
            ytms.window.sendEvent(event)
            try await Task.sleep(for: .milliseconds(20))
        }
        let isPlaying = ytms.player.isPlaying   // settling pauses it
        try await ytms.settle()
        return isPlaying
    }

    /// The rows chosen: those VoiceOver offers to deselect.
    private func chosen(in ytms: TestWindow) async throws -> [String] {
        try await ytms.pageElements.all.filter { row in
            let ask = #selector(NSAccessibilityProtocol.accessibilityCustomActions)
            guard row.object.responds(to: ask) else { return false }
            let actions = row.object.perform(ask)?.takeUnretainedValue() as? [NSAccessibilityCustomAction] ?? []
            return actions.contains { $0.name == "Deselect" }
        }.map { String($0.label.suffix(6)) }   // "Paused, Song 2"
    }

    @Test func oneClickPlaysASongAndItsRowGoesOnWithTheMusic() async throws {
        try await TestWindow.with(Self.small) { ytms in
            try await ytms.open("songs")
            #expect(try await click("Song 2", in: ytms))
            #expect(ytms.player.current?.videoID == "song2")
            #expect(try await chosen(in: ytms) == ["Song 2"])
            #expect(try await !click("Song 2", count: 2, in: ytms), "a double-click's second one changes nothing")
            #expect(ytms.player.current?.videoID == "song2")
            try await ytms.press("Next")
            #expect(ytms.player.current?.videoID == "song3")
            #expect(try await chosen(in: ytms) == ["Song 3"])
        }
    }
}

private final class Current { nonisolated(unsafe) var event: NSEvent? }
