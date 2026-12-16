import SwiftUI

/// The moving bars' loop, played by Core Animation: under 1% of one core. A SwiftUI animation has the whole Settings
/// pane laid out again for every frame, at 25% to 40%.
struct MovingBars: NSViewRepresentable {
    let ground: NSImage
    let size: Double

    func makeNSView(context: Context) -> NSView {
        let loop = CAKeyframeAnimation(keyPath: "contents")
        loop.values = DockBars.loop(on: ground, size: size).compactMap(\.cgImage)
        loop.calculationMode = .discrete
        loop.duration = DockBars.loopTime
        loop.repeatCount = .infinity
        loop.isRemovedOnCompletion = false
        let view = NSView()
        view.wantsLayer = true
        view.layer?.add(loop, forKey: nil)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
