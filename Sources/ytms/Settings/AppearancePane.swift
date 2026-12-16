import SwiftUI

struct AppearancePane: View {
    @AppStorage("playerStyle") private var style = PlayerStyle.toolbar
    @AppStorage("appearance") private var appearance = AppearanceMode.automatic
    @AppStorage("accent") private var accent = AccentChoice.red
    @AppStorage("liquidGlass") private var liquidGlass = true
    @AppStorage("livingArtwork") private var livingArtwork = true
    @AppStorage("sidebarHoverReveal") private var sidebarHoverReveal = false
    @AppStorage(PlayingIcon.key) private var playingIcon = PlayingIcon.movingBars

    var body: some View {
        Form {
            Section("Theme") {
                LabeledContent("Style") {
                    HStack(spacing: 14) {
                        ForEach(PlayerStyle.allCases) { option in
                            StyleTile(style: option, isSelected: style == option) { style = option }
                        }
                    }
                    .accessibilityRepresentation {
                        Picker("Style", selection: $style) {
                            ForEach(PlayerStyle.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.radioGroup)
                    }
                }
                Picker("Appearance", selection: $appearance) {
                    Text("Automatic").tag(AppearanceMode.automatic)
                    Text("Light").tag(AppearanceMode.light)
                    Text("Dark").tag(AppearanceMode.dark)
                }
                .tint(.primary)
                // Here too, not only in the main window: with it closed, Settings and the mini player still follow.
                .onChange(of: appearance) { NSApp.appearance = appearance.nsAppearance }
                LabeledContent {
                    AccentSwatches(selection: $accent)
                        .onChange(of: accent) { accent.applyToAppKit() }
                } label: {
                    Text("Accent color")
                    Text("System follows your Mac. With Multicolor, ytms uses its own red.")
                }
            }
            Section {
                Toggle(isOn: $liquidGlass) {
                    Text("Liquid Glass")
                    Text("Translucent sidebar, toolbar, player and panels that pick up the artwork behind them. "
                         + "Off: solid surfaces.")
                }
                Toggle(isOn: $livingArtwork) {
                    Text("Living artwork")
                    Text("The album art drifts behind Now Playing. Off: a still blur.")
                }
            } header: {
                Text("Materials")
            } footer: {
                Text("ytms also follows Reduce Transparency and Reduce Motion in "
                     + "System Settings › Accessibility › Display.")
                    .foregroundStyle(.secondary)
            }
            Section("Sidebar and Dock") {
                Toggle(isOn: $sidebarHoverReveal) {
                    Text("Show sidebar on hover")
                    Text("When the sidebar is hidden, move the pointer to the left edge of the window to peek at it.")
                }
                LabeledContent {
                    HStack(spacing: 14) {
                        ForEach(PlayingIcon.allCases) { option in
                            PlayingIconTile(icon: option, isSelected: playingIcon == option) { playingIcon = option }
                        }
                    }
                    .accessibilityRepresentation {
                        Picker("Dock icon while a song plays", selection: $playingIcon) {
                            ForEach(PlayingIcon.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.radioGroup)
                    }
                } label: {
                    Text("Dock icon while a song plays")
                    Text("With Reduce Motion or Low Power Mode on, the bars stand still beside the Y.")
                }
            }
        }
        .formStyle(.grouped)
    }
}
