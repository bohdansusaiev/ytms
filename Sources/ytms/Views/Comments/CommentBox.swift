import AppKit
import SwiftUI
import YTMKit

/// The box to comment in. Reply on a comment makes it a reply to that one ("Replying to @…", ✕ to stop);
/// Return starts a new line; ⌘↩ or Comment posts.
struct CommentBox: View {
    let comments: SongComments
    /// The first page is in, so there's something to post to.
    let isReady: Bool
    @Environment(Account.self) private var account
    @FocusState private var isFocused: Bool
    @State private var extendedWindowBy: CGFloat = 0

    private static let buttonsHeight: CGFloat = 34
    private static let baseEditorHeight: CGFloat = 32
    @State private var editorHeight = baseEditorHeight

    var body: some View {
        @Bindable var comments = comments
        let isEmpty = comments.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isReply = comments.replyTarget != nil
        let showsActions = isFocused || !comments.draft.isEmpty || isReply
        let placeholder = isReply ? String(localized: "Add a reply…") : String(localized: "Add a comment…")
        let desiredExtraHeight = (showsActions ? Self.buttonsHeight : 0) + max(0, editorHeight - Self.baseEditorHeight)

        VStack(alignment: .leading, spacing: 8) {
            if let target = comments.replyTarget {
                HStack(spacing: 4) {
                    Text("Replying to").foregroundStyle(.secondary)
                    Text(target.author).fontWeight(.semibold).lineLimit(1)
                    Spacer(minLength: 4)
                    Button("Don't Reply", systemImage: "xmark", action: stopReplying)
                        .labelStyle(.iconOnly)
                        .font(.system(size: 9, weight: .bold))
                        .buttonStyle(GlyphButtonStyle(size: 20))
                        .background(.white.opacity(0.12), in: .circle)
                        .help("Don't reply")
                }
                .font(.system(size: 12))
                .padding(.leading, 38)
            }
            HStack(alignment: .top, spacing: 10) {
                ArtworkView(url: account.info?.photo)
                    .frame(width: 28, height: 28)
                    .clipShape(.circle)
                    .padding(.top, 2)
                    .accessibilityHidden(true)
                // The placeholder, then, unseen, the text again: it gives the box its height, 1 to 5 lines, wrapped
                // ones too. A TextEditor on its own takes all the room there is.
                Text(verbatim: comments.draft.isEmpty ? placeholder : comments.draft + "\u{200B}")
                    .font(.body)
                    .lineLimit(1...5)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(.secondary)
                    .opacity(comments.draft.isEmpty ? 1 : 0)
                    .accessibilityHidden(true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .overlay {
                        TextEditor(text: $comments.draft)
                            .font(.body)
                            .scrollContentBackground(.hidden)
                            .focused($isFocused)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 8)
                            .disabled(!isReady || comments.isPosting)
                            .accessibilityLabel(placeholder)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { editorHeight = $0 }
                    .background(.white.opacity(0.1), in: .rect(cornerRadius: 17))
                    .overlay {
                        RoundedRectangle(cornerRadius: 17)
                            .strokeBorder(.tint, lineWidth: 2)
                            .opacity(isFocused ? 0.7 : 0)
                    }
            }
            if showsActions {
                HStack(spacing: 8) {
                    ViewThatFits(in: .horizontal) {   // no room for it in a narrow mini player
                        Text("⌘↩ to post").font(.system(size: 11)).foregroundStyle(.secondary)
                        Color.clear.frame(width: 0, height: 0)
                    }
                    .layoutPriority(1)
                    Spacer(minLength: 4)
                    Button("Cancel", action: cancel)
                        .buttonStyle(.bordered)
                        .fixedSize()
                        .layoutPriority(1)
                    Button(comments.isPosting ? "Posting…" : isReply ? "Reply" : "Comment", action: post)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(isEmpty || comments.isPosting)
                        .fixedSize()
                        .layoutPriority(1)
                }
                .controlSize(.small)
                .buttonBorderShape(.capsule)
                .padding(.leading, 38)
            }
        }
        .onChange(of: comments.replyTarget) { _, target in
            if target != nil { isFocused = true }
        }
        .onChange(of: desiredExtraHeight) { _, target in
            adjustMiniPlayerHeight(to: target)
        }
    }

    /// Extends the Mini Player window downward when buttons appear or newlines are added so the
    /// text box stays pinned in place instead of jumping upward, clamped to the screen bottom edge.
    private func adjustMiniPlayerHeight(to targetExtra: CGFloat) {
        guard let window = NSApp.keyWindow,
              window.identifier?.rawValue.hasPrefix(MiniPlayer.id) == true else { return }
        let wantedDelta = targetExtra - extendedWindowBy
        guard abs(wantedDelta) > 0.5 else { return }
        var frame = window.frame
        let minY = window.screen?.visibleFrame.minY ?? 0
        let appliedDelta: CGFloat = wantedDelta > 0
            ? min(wantedDelta, max(0, frame.origin.y - minY))
            : max(wantedDelta, -extendedWindowBy)
        guard abs(appliedDelta) > 0.5 else { return }
        frame.origin.y -= appliedDelta
        frame.size.height += appliedDelta
        extendedWindowBy += appliedDelta
        window.setFrame(frame, display: true, animate: false)
    }

    private func stopReplying() { comments.replyTarget = nil }

    private func cancel() {
        comments.draft = ""
        comments.replyTarget = nil
        isFocused = false
    }

    private func post() {
        Task {
            await comments.post(as: account.info)
            if comments.draft.isEmpty { isFocused = false }
        }
    }
}
