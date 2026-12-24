import SwiftUI

/// Play and Pause as a filled accent circle, a white or dark glyph: the floating bar's and the sidebar card's.
struct ProminentPlayStyle: ButtonStyle {
    var size: CGFloat = 38

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: size * 0.42))
            .foregroundStyle(OnAccent())
            .frame(width: size, height: size)
            .background(.tint, in: .circle)
            .contentShape(.circle)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(duration: 0.3, bounce: 0.5), value: configuration.isPressed)
    }
}

extension PrimitiveButtonStyle where Self == ProminentButtonStyle {
    /// The main action's button, in the accent, its words in `OnAccent`: macOS's own are white, whatever the accent.
    static var prominent: ProminentButtonStyle { ProminentButtonStyle() }
}

struct ProminentButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View { ProminentButton(configuration: configuration) }
}

private struct ProminentButton: View {
    let configuration: PrimitiveButtonStyleConfiguration
    @AppStorage("accent") private var accent = AccentChoice.standard
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        // Disabled, or in a window that isn't in use, macOS greys it, and its own words go with that.
        let isLight = accent.isLight(in: colorScheme, macIsMulticolor: MacAccent.shared.isMulticolor)
            && appearsActive && isEnabled
        Button(role: configuration.role, action: configuration.trigger) {
            if isLight { configuration.label.foregroundStyle(OnAccent()) } else { configuration.label }
        }
        .buttonStyle(.borderedProminent)
    }
}
