import AVKit
import SwiftUI

/// AirPlay: the system's route picker, drawn as one of our round glyph buttons (a soft circle
/// under the pointer; on glass of its own where it stands alone, as in Now Playing).
///
/// It routes the app's audio, not one player. Given a `player`, each picker makes an output context
/// of its own and moves that player onto it, so a second picker (Now Playing's over the toolbar's)
/// would pull the song back to the Mac and leave the two decks on different routes. With no player,
/// every picker works on the app's one shared context, which both decks follow.
struct AirPlayButton: View {
    var size: CGFloat = 32
    var onGlass = false
    @AppStorage("accent") private var accent = AccentChoice.standard
    @State private var hovering = false

    var body: some View {
        RoutePicker(activeColor: accent.tint.map(NSColor.init) ?? .controlAccentColor)
            .frame(width: 20, height: 20)   // the picker fits its glyph to its frame: this size matches the others'
            .frame(width: size, height: size)
            .background(hovering ? AnyShapeStyle(.fill.quaternary) : AnyShapeStyle(.clear), in: .circle)
            .background {
                if onGlass { Color.clear.modifier(PlayerSurface(cornerRadius: size / 2)) }
            }
            .onHover { hovering = $0 }
    }

    /// AVRoutePickerView, borderless, its glyph in the label colour, or the accent while AirPlay is on.
    private struct RoutePicker: NSViewRepresentable {
        let activeColor: NSColor

        func makeNSView(context: Context) -> AVRoutePickerView {
            let picker = SlotPicker()
            picker.isRoutePickerButtonBordered = false
            return picker
        }

        func updateNSView(_ picker: AVRoutePickerView, context: Context) {
            // Now Playing is dark whatever the Mac's appearance: the glyph and its menu follow.
            picker.appearance = NSAppearance(named: context.environment.colorScheme == .dark ? .darkAqua : .aqua)
            picker.setRoutePickerButtonColor(.labelColor, for: .normal)
            picker.setRoutePickerButtonColor(.secondaryLabelColor, for: .normalHighlighted)
            picker.setRoutePickerButtonColor(activeColor, for: .active)
            picker.setRoutePickerButtonColor(activeColor.withAlphaComponent(0.7), for: .activeHighlighted)
        }
    }

    /// The system's picker, kept to its place: it's 40 pt wide whatever its frame, and took the clicks on the edges of
    /// the buttons beside it. Its own name is "show external playback menu", whatever SwiftUI's label says.
    private final class SlotPicker: AVRoutePickerView {
        private var slot: NSRect { bounds.insetBy(dx: max(0, bounds.width - 32) / 2, dy: 0) }

        override func hitTest(_ point: NSPoint) -> NSView? {
            slot.contains(convert(point, from: superview)) ? super.hitTest(point) : nil
        }

        override func accessibilityLabel() -> String? { "AirPlay" }

        override func accessibilityFrame() -> NSRect {
            window?.convertToScreen(convert(slot, to: nil)) ?? super.accessibilityFrame()
        }
    }
}
