import AppKit
import SwiftUI

/// A download row: cover, title, summary, and size or download progress.
/// Collections open their Downloads hierarchy view when `onOpen` is provided; songs play directly.
struct DownloadRow: View {
    let item: DownloadItem
    var onOpen: (() -> Void)?
    @Environment(Downloads.self) private var downloads
    @Environment(Player.self) private var player

    var body: some View {
        Button(action: primaryAction) {
            HStack(spacing: 12) {
                ArtworkView(url: item.artworkURL, size: .row)
                    .frame(width: 38, height: 38)
                    .clipShape(.rect(cornerRadius: 5))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).fontWeight(.medium)
                    Text(item.summary).font(.callout).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    let size = downloads.size(of: item)
                    if let share = downloads.progress(of: item) {
                        ProgressView(value: share)
                            .controlSize(.small)
                            .frame(width: 120)
                        Text(share, format: .percent.precision(.fractionLength(0)))
                    } else if size > 0 {
                        Text(size, format: .byteCount(style: .file))
                    } else {
                        Text("Waiting")
                    }
                    if onOpen != nil && item.kind != .song {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
            .frame(height: 50)
            .contentShape(.rect)
            .modifier(RowHighlight(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Play", systemImage: "play.fill", action: play)
            Divider()
            if item.kind == .album {
                LibraryMenu(item: .downloadedAlbum(item.id, item.title, item.subtitle, item.artworkURL))
            }
            Button("Remove Download", systemImage: "trash", action: remove)
            Button("Show in Finder", systemImage: "folder", action: showInFinder)
        }
    }

    private func primaryAction() {
        if let onOpen, item.kind != .song {
            onOpen()
        } else {
            play()
        }
    }

    private func play() {
        player.play(downloads.queueItems(item), from: item.title, recording: item.card)
    }

    private func remove() { downloads.remove(item) }

    private func showInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting(downloads.files(item))
    }
}
