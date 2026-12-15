import AppKit
import SwiftUI

extension View {
    /// Holds the main window's keyboard focus, without a ring, and takes it back when the window returns from out of
    /// sight (behind the mini player, ⌘H). macOS gives it to the window's first button then: with keyboard navigation
    /// on, Shuffle and its ring.
    func holdsFocus(_ focus: FocusState<Bool>.Binding) -> some View { modifier(HoldsFocus(focus: focus)) }
}

private struct HoldsFocus: ViewModifier {
    let focus: FocusState<Bool>.Binding
    /// Whether this had the focus when the window went out of sight; nil while it's in sight.
    @State private var hadFocus: Bool?
    private static let visibility = NotificationCenter.default
        .publisher(for: NSWindow.didChangeOcclusionStateNotification)

    func body(content: Content) -> some View {
        content
            .focusable()
            .focusEffectDisabled()
            .focused(focus)
            // Not the window turning active: a click into the search field does that too, and the cursor stays there.
            .onReceive(Self.visibility) { note in
                guard let window = note.object as? NSWindow,
                      window.identifier?.rawValue.hasPrefix("main") == true else { return }
                if !window.occlusionState.contains(.visible) {
                    hadFocus = hadFocus ?? focus.wrappedValue
                } else {
                    if hadFocus == true { focus.wrappedValue = true }
                    hadFocus = nil
                }
            }
    }
}
