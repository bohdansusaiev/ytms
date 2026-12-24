import AppKit

/// Whether anyone can see ytms: a window of it that isn't covered, minimised or in another Space. Its item in the menu
/// bar is a window too, always there.
@MainActor enum WindowsInView {
    static var any: Bool {
        guard let app = NSApp else { return true }   // tests, without an app
        return app.windows.contains {
            $0.isVisible && $0.occlusionState.contains(.visible) && $0.className != "NSStatusBarWindow"
        }
    }
}
