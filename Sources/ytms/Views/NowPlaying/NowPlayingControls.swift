import AppKit
import SwiftUI
import YTMKit

/// Now Playing's transport: big Previous, Play/Pause on glass, Next; Shuffle and Repeat at the ends.
struct NowPlayingTransport: View {
    var spacing: CGFloat = 22
    var scale: CGFloat = 1
    @Environment(Player.self) private var player
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        @Bindable var player = player
        let smallBtn = (38 * scale).rounded()
        let skipBtn = (48 * scale).rounded()
        let playBtn = (62 * scale).rounded()
        HStack(spacing: spacing) {
            Toggle(isOn: $player.isShuffled) {
                Label("Shuffle", systemImage: "shuffle")
                    .font(.system(size: (18 * scale).rounded()))
                    .frame(width: smallBtn, height: smallBtn)
                    .overlay(alignment: .bottom) {
                        if differentiateWithoutColor && player.isShuffled {
                            Circle().frame(width: 4, height: 4).offset(y: -3)
                        }
                    }
                    .contentShape(.circle)
            }
            .foregroundStyle(player.isShuffled ? AnyShapeStyle(.tint) : AnyShapeStyle(.white))
            Button(action: player.previous) {
                Label("Previous", systemImage: "backward.fill")
                    .font(.system(size: (26 * scale).rounded()))
                    .frame(width: skipBtn, height: skipBtn)
                    .contentShape(.circle)
            }
            Button(action: player.togglePlay) {
                Label(player.isPlaying ? "Pause" : "Play",
                      systemImage: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: (28 * scale).rounded()))
                    .frame(width: playBtn, height: playBtn)
                    .contentShape(.circle)
            }
            .glassCircle()
            .contentTransition(.symbolEffect(.replace))
            Button(action: player.next) {
                Label("Next", systemImage: "forward.fill")
                    .font(.system(size: (26 * scale).rounded()))
                    .frame(width: skipBtn, height: skipBtn)
                    .contentShape(.circle)
            }
            Button { player.repeats = player.repeats.next } label: {
                Label("Repeat", systemImage: player.repeats.symbol)
                    .font(.system(size: (18 * scale).rounded()))
                    .frame(width: smallBtn, height: smallBtn)
                    .overlay(alignment: .bottom) {
                        if differentiateWithoutColor && player.repeats != .off {
                            Circle().frame(width: 4, height: 4).offset(y: -3)
                        }
                    }
                    .contentShape(.circle)
            }
            .foregroundStyle(player.repeats == .off ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
            .repeatDescribed(player.repeats)
        }
        .toggleStyle(.button)
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
    }
}

/// Now Playing's song More menu.
struct NowPlayingMoreMenu: View {
    let item: QueueItem?
    var size: CGFloat = 36
    @Environment(Player.self) private var player
    @Environment(Account.self) private var account
    @Environment(Downloads.self) private var downloads
    @Environment(\.page) private var page
    @Environment(\.showsNowPlaying) private var showsNowPlaying

    var body: some View {
        Menu {
            if let item, let url = URL(string: "https://music.youtube.com/watch?v=\(item.videoID)") {
                let track = Track(item)
                Button("Start Radio", systemImage: "dot.radiowaves.left.and.right", action: startRadio)
                Divider()
                if account.isSignedIn {
                    let liked = account.likedIDs.contains(item.videoID)
                    let disliked = account.dislikedIDs.contains(item.videoID)
                    if !liked {
                        if disliked {
                            Button("Remove Dislike", systemImage: "hand.thumbsdown.slash") {
                                Task { await account.rate(item.videoID, .indifferent) }
                            }
                        } else {
                            Button("Dislike", systemImage: "hand.thumbsdown") {
                                player.next()
                                Task { await account.rate(item.videoID, .dislike) }
                            }
                        }
                    }
                    LibraryMenu(item: .track(track))
                    AddToPlaylistMenu(tracks: [track])
                }
                let downloaded = downloads.contains(item.videoID)
                Button(downloaded ? "Remove Download" : "Download",
                       systemImage: downloaded ? "trash" : "arrow.down.circle") {
                    if downloaded { downloads.remove(videoID: item.videoID) } else { downloads.download(track) }
                }
                Divider()
                if let artistID = item.artistID {
                    Button("Go to Artist", systemImage: "music.microphone") { open(.artist(artistID)) }
                }
                if let albumID = item.albumID {
                    Button("Go to Album", systemImage: "square.stack") { open(.collection(albumID)) }
                }
                Divider()
                Button("Copy Link", systemImage: "link") { copy(url) }
                ShareMenuItem(item: url)
            }
        } label: {
            Label("More", systemImage: "ellipsis")
                .frame(width: size, height: size)
                .contentShape(.circle)
        }
        .labelStyle(.iconOnly)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .glassCircle()
        .opacity(item == nil ? 0.4 : 1)
        .disabled(item == nil)
    }

    private func startRadio() {
        guard let item else { return }
        Task { await player.playRadio(from: item) }
    }

    private func open(_ target: SidebarItem) {
        showsNowPlaying?.wrappedValue = false
        page?.wrappedValue = target
    }

    private func copy(_ url: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
    }
}
