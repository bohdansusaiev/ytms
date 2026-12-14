import SwiftUI
import YTMKit

/// The comments, lazily: shimmering stand-ins while the first page or another order loads, then the comments, and at
/// the end the next page's stand-ins, whose coming into view loads it.
struct CommentList: View {
    let comments: SongComments
    /// The first page is on its way.
    let isLoading: Bool
    /// When set, reveals comments in increments of `pageSize` on scroll (e.g. 5 in Mini Player).
    var pageSize: Int?
    @State private var visibleCount = 5

    var body: some View {
        let displayed = pageSize != nil ? Array(comments.comments.prefix(visibleCount)) : comments.comments
        let hasMoreLoaded = pageSize != nil && visibleCount < comments.comments.count

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if isLoading || comments.isSorting {
                    CommentSkeleton()
                } else if comments.comments.isEmpty {
                    Text("No comments yet. Be the first.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                } else {
                    ForEach(displayed) { CommentRow(comment: $0, comments: comments) }
                    if hasMoreLoaded, let step = pageSize {
                        Color.clear
                            .frame(height: 1)
                            .onAppear { visibleCount += step }
                    } else if comments.loadingMoreFailed {
                        Button("Couldn't load more comments. Try Again", action: loadMore)
                            .buttonStyle(.plain)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    } else if let token = comments.continuation {
                        CommentSkeleton(count: 2).task(id: token) { await comments.loadMore() }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
        }
        .onAppear {
            if let pageSize { visibleCount = pageSize }
        }
        .onChange(of: comments.videoID) { _, _ in
            if let pageSize { visibleCount = pageSize }
        }
        .onChange(of: comments.isSorting) { _, sorting in
            if sorting, let pageSize { visibleCount = pageSize }
        }
    }

    private func loadMore() {
        Task { await comments.loadMore() }
    }
}
