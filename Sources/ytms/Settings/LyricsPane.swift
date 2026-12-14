import SwiftUI
import YTMKit

/// Settings › Lyrics: where Now Playing's lyrics come from, and how large they show.
struct LyricsPane: View {
    @AppStorage("lyricsSource") private var source = LyricsPreference.automatic
    @AppStorage("lyricsTextSize") private var textSize = LyricsTextSize.medium

    var body: some View {
        Form {
            Section {
                Picker(selection: $source) {
                    Text("Automatic").tag(LyricsPreference.automatic)
                    Text("LRCLib").tag(LyricsPreference.lrclib)
                    Text("YouTube Music").tag(LyricsPreference.youTubeMusic)
                } label: {
                    Text("Source")
                    Text("Tries each source in turn and uses the first with synced lyrics.")
                }
                .tint(.primary)
                Picker("Text size", selection: $textSize) {
                    Text("Small").tag(LyricsTextSize.small)
                    Text("Medium").tag(LyricsTextSize.medium)
                    Text("Large").tag(LyricsTextSize.large)
                }
                .pickerStyle(.segmented)
            }
        }
        .formStyle(.grouped)
    }
}
