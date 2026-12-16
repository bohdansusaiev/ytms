import SwiftUI

/// The icon with bars for its mark, drawn on the icon's own 1024-point grid with the mark's strokes: 116 wide, round
/// ends, the third (the second song's) at about half strength.
struct DockBars: View {
    /// Each bar's height.
    let heights: [Double]
    let ground: NSImage
    let size: Double

    /// The bars at a moment of their loop, 0 to 1, which ends where it starts. Each has its own rhythm, so they don't
    /// move as one.
    nonisolated static func heights(at moment: Double) -> [Double] {
        zip([0, 2.1, 4.2], [(180, 430), (290, 568), (200, 490)]).map { start, range in
            let turn = moment * 2 * .pi
            let level = 0.5 + 0.3 * sin(turn + start) + 0.2 * sin(2 * turn + start * 2)
            return range.0 + (range.1 - range.0) * level
        }
    }

    /// Thirty frames a second: at ten the bars visibly jumped.
    static let loopTime = 2.0
    static let frameCount = 60

    static func loop(on ground: NSImage, size: Double) -> [ImageRenderer<DockBars>] {
        (0..<frameCount).map { frame in
            let heights = heights(at: Double(frame) / Double(frameCount))
            let renderer = ImageRenderer(content: DockBars(heights: heights, ground: ground, size: size))
            renderer.scale = 2
            return renderer
        }
    }

    var body: some View {
        let scale = size / 1024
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
        .frame(width: size, height: size)
        .background { Image(nsImage: ground).resizable() }
    }
}
