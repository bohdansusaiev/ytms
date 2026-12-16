import SwiftUI

/// The Dock icon this choice shows while a song plays.
struct PlayingIconTile: View {
    let icon: PlayingIcon
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        SettingsTile(title: icon.title, isSelected: isSelected, size: CGSize(width: 56, height: 56), action: action) {
            Image(nsImage: icon.picture ?? NSApp.applicationIconImage).resizable()
        }
    }
}
