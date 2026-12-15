import SwiftUI
import Testing
@testable import ytms

@MainActor struct CommentBoxTests {
    private func height(_ draft: String) -> CGFloat {
        let comments = SongComments()
        comments.draft = draft
        return NSHostingView(rootView: CommentBox(comments: comments, isReady: true).environment(Account())
            .frame(width: 300)).fittingSize.height
    }

    @Test func theBoxGrowsWithItsText() {
        let one = height("Hi"), wrapped = height(String(repeating: "a long comment ", count: 8))
        #expect(wrapped > one + 20, "wrapped lines count, not only typed ones")
        #expect(height("Hi\n") > one + 10, "a new line shows as soon as it's typed")
        #expect(height(String(repeating: "line\n", count: 30)) == height(String(repeating: "line\n", count: 8)))
    }
}
