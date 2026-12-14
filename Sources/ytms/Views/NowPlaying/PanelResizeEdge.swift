import SwiftUI

/// A sidebar or panel's resizable edge: drag to widen or narrow, or double-click to reset to minimum width.
struct PanelResizeEdge: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    var edge: HorizontalEdge = .leading
    var onReset: (() -> Void)?
    /// The width when the drag began.
    @State private var start: Double?

    var body: some View {
        Color.clear
            .frame(width: 8)
            .contentShape(.rect)
            .pointerStyle(.columnResize(directions: .all))
            .gesture(drag)
            .onTapGesture(count: 2) {
                if let onReset { onReset() } else { width = range.lowerBound }
            }
            .offset(x: edge == .leading ? -4 : 4)   // straddles the edge
            .accessibilityHidden(true)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { drag in
                let from = start ?? width
                start = from
                let delta = edge == .leading ? -drag.translation.width : drag.translation.width
                width = min(max(from + delta, range.lowerBound), range.upperBound)
            }
            .onEnded { _ in start = nil }
    }
}
