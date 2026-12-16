import SwiftUI

/// The icon with bars for its mark, drawn on the icon's own 1024-point grid with the mark's strokes: 116 wide, round
/// ends, the third (the second song's) at about half strength.
struct DockBars: View {
    /// Each bar's height.
    let heights: [Double]
    let ground: NSImage

    /// The bars at a moment of their loop, 0 to 1, which ends where it starts. Each has its own rhythm, so they don't
    /// move as one.
    nonisolated static func heights(at moment: Double) -> [Double] {
        zip([0, 2.1, 4.2], [(180, 430), (290, 568), (200, 490)]).map { start, range in
            let turn = moment * 2 * .pi
            let level = 0.5 + 0.3 * sin(turn + start) + 0.2 * sin(2 * turn + start * 2)
            return range.0 + (range.1 - range.0) * level
        }
    }

    var body: some View {
        let scale = 128.0 / 1024
        HStack(spacing: 74 * scale) {
            ForEach(heights.indices, id: \.self) { bar in
                Capsule()
                    .fill(.white.opacity(bar == 2 ? 0.55 : 1))
                    .frame(width: 116 * scale, height: heights[bar] * scale)
            }
        }
        .compositingGroup()
        .shadow(color: Color(red: 0.24, green: 0.016, blue: 0.07).opacity(0.32), radius: 18 * scale, y: 14 * scale)
        .offset(y: 6 * scale)
        .frame(width: 128, height: 128)
        .background { Image(nsImage: ground).resizable() }
    }
}
