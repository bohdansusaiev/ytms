import SwiftUI

/// The Repeat button, as Shuffle's toggle looks, but with three states: each click goes on to the next.
struct RepeatButton: View {
    @Environment(Player.self) private var player

    var body: some View {
        Button { player.repeats = player.repeats.next } label: {
            Label("Repeat", systemImage: player.repeats.symbol)
                .foregroundStyle(player.repeats == .off ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint))
        }
        .repeatDescribed(player.repeats)
    }
}

extension View {
    /// A Repeat button's state, for VoiceOver and the pointer.
    func repeatDescribed(_ repeats: Repeat) -> some View {
        accessibilityValue(repeats.name)
            .accessibilityAddTraits(repeats == .off ? [] : .isSelected)
            .help("Repeat: \(repeats.name)")
    }
}

/// Repeat's three states in a menu, as a submenu.
struct RepeatPicker: View {
    @Bindable var player: Player

    var body: some View {
        Picker("Repeat", systemImage: player.repeats.symbol, selection: $player.repeats) {
            ForEach(Repeat.allCases, id: \.self) { Text($0.name) }
        }
        .pickerStyle(.menu)
    }
}
