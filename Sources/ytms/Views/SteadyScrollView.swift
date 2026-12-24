import SwiftUI

/// A scroll view for pages whose height goes by their width, as a grid of covers does. Its content is as wide with a
/// scroll bar beside it as without: where macOS always shows the bars (a mouse is plugged in), a page that only just
/// fits would lose its bar, widen, grow too tall, get the bar back and shrink, without end, the app frozen.
struct SteadyScrollView<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.pageMargins) private var margins
    /// From side to side, the bar's place included; nil until it's been laid out once.
    @State private var width: CGFloat?
    @State private var barWidth = Self.currentBarWidth

    var body: some View {
        ScrollView {
            content
                .frame(width: width.map { max(0, $0 - margins.leading - margins.trailing - barWidth) },
                       alignment: .leading)
                // The scroll view goes by its window, not by the width its content had last.
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
        .keepsPlace()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onReceive(Self.barStyleChanges) { _ in barWidth = Self.currentBarWidth }
    }

    /// A mouse plugged in or out, or the setting changed.
    private static var barStyleChanges: NotificationCenter.Publisher {
        NotificationCenter.default.publisher(for: NSScroller.preferredScrollerStyleDidChangeNotification)
    }

    /// What a scroll bar takes from the page: nothing where it floats over it.
    private static var currentBarWidth: CGFloat {
        NSScroller.preferredScrollerStyle == .legacy
            ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
    }
}
