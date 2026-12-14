import SwiftUI

/// Trailing progress indicator for the sidebar's Downloads row while downloads are active.
/// Shows an aggregate progress ring and remaining count; clicking opens a popover listing every
/// active download with its individual progress bar and cancel button.
struct SidebarDownloadsProgress: View {
    let openDownloads: () -> Void
    @Environment(Downloads.self) private var downloads
    @State private var showsPopover = false

    var body: some View {
        if let share = downloads.overallProgress {
            let count = downloads.progress.count
            Button {
                showsPopover.toggle()
            } label: {
                HStack(spacing: 5) {
                    Text(count > 1 ? "\(count)" : share.formatted(.percent.precision(.fractionLength(0))))
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                    ProgressRing(progress: share)
                        .frame(width: 14, height: 14)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(.fill.quaternary, in: .capsule)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .help("Show active downloads")
            .accessibilityLabel(
                "Active downloads: \(count), \(share.formatted(.percent.precision(.fractionLength(0))))"
            )
            .popover(isPresented: $showsPopover, arrowEdge: .trailing) {
                ActiveDownloadsPopover {
                    showsPopover = false
                    openDownloads()
                }
            }
            .onChange(of: downloads.progress.isEmpty) { _, empty in
                if empty { showsPopover = false }
            }
        }
    }
}

struct ProgressRing: View {
    let progress: Double

    var body: some View {
        ZStack {
            Circle()
                .stroke(.fill.tertiary, lineWidth: 2)
            Circle()
                .trim(from: 0, to: min(1, max(0.04, progress)))
                .stroke(.tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

private struct ActiveDownloadsPopover: View {
    let openDownloads: () -> Void
    @Environment(Downloads.self) private var downloads

    var body: some View {
        let items = downloads.activeItems
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Downloading")
                    .font(.headline)
                Spacer()
                Button("View All", action: openDownloads)
                    .buttonStyle(.link)
                    .controlSize(.small)
            }
            if items.isEmpty {
                Text("All downloads finished.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(items) { item in
                            ActiveDownloadRow(item: item)
                        }
                    }
                }
                .frame(maxHeight: 260)
            }
        }
        .padding(14)
        .frame(width: 300)
    }
}

private struct ActiveDownloadRow: View {
    let item: DownloadItem
    @Environment(Downloads.self) private var downloads

    var body: some View {
        let share = downloads.progress(of: item) ?? 0
        HStack(spacing: 10) {
            ArtworkView(url: item.artworkURL)
                .frame(width: 34, height: 34)
                .clipShape(.rect(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    ProgressView(value: share)
                        .controlSize(.small)
                    Text(share, format: .percent.precision(.fractionLength(0)))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 32, alignment: .trailing)
                }
            }
            Button("Cancel Download", systemImage: "xmark.circle.fill") {
                downloads.remove(item)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Cancel download")
        }
    }
}
