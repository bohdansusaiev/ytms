import AppKit
import Testing
@testable import ytms

@MainActor struct MiniPlayerWindowTests {
    private final class Owner: NSObject, NSWindowDelegate {}

    @Test func closingGivesTheWindowItsDelegateBack() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 280, height: 280), styleMask: [.titled],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let owner = Owner()
        window.delegate = owner
        for _ in 0..<2 {   // opened, closed, opened again
            let hook = MiniPlayerWindowStyle.Hook()
            window.contentView?.addSubview(hook)
            #expect(window.delegate !== owner)
            hook.removeFromSuperview()
            #expect(window.delegate === owner)
        }
    }
}
