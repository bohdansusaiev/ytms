import AppKit
import SwiftUI

/// The mini player's window as its ⋯ menu sets it: above other apps' windows or not, on every Space
/// (and beside full-screen apps) or only this one, and native AppKit resizing for Cover / Tall while
/// keeping Strip strictly fixed and non-resizable.
struct MiniPlayerWindowStyle: NSViewRepresentable {
    let keepsOnTop: Bool
    let onAllSpaces: Bool
    let form: MiniPlayerForm
    let reduceMotion: Bool
    let onFormChange: (MiniPlayerForm) -> Void

    func makeNSView(context: Context) -> Hook { Hook() }

    func updateNSView(_ hook: Hook, context: Context) {
        let formChanged = hook.lastForm != form
        hook.style = self
        hook.apply(formChanged: formChanged)
    }

    final class Hook: NSView {
        var style: MiniPlayerWindowStyle?
        var lastForm: MiniPlayerForm?
        private var delegateProxy: ResizeDelegateProxy?
        private var rememberedCoverWidth: CGFloat = 280
        private var rememberedPanelHeight: CGFloat = 260
        private var resizeStartFrame: NSRect?
        private var isBottomAnchored = false
        private var lastLiveWidth: CGFloat = 280
        private var isApplyingFrame = false

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            delegateProxy?.detach(from: window)
            delegateProxy = nil
        }

        override func viewDidMoveToWindow() {
            lastForm = nil
            guard let window else { return }
            let proxy = ResizeDelegateProxy(hook: self, forwardingTo: window.delegate)
            window.delegate = proxy
            delegateProxy = proxy
            apply(formChanged: true)
        }

        func apply(formChanged: Bool) {
            guard let window, let style else { return }
            for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                window.standardWindowButton(button)?.isHidden = true
            }
            window.level = style.keepsOnTop ? .floating : .normal
            let everywhere: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            if style.onAllSpaces {
                window.collectionBehavior.formUnion(everywhere)
            } else {
                window.collectionBehavior.subtract(everywhere)
            }

            let shouldAnimate = formChanged && lastForm != nil && !style.reduceMotion
            let bounds = screenBounds(for: window)
            if style.form == .strip {
                let stripSize = MiniPlayerForm.strip.size
                window.styleMask.remove(.resizable)
                window.minSize = stripSize
                window.maxSize = stripSize
                if formChanged || window.frame.size != stripSize {
                    setFrame(on: window, size: stripSize, visible: bounds.visible, animated: shouldAnimate)
                }
            } else {
                window.styleMask.insert(.resizable)
                window.minSize = NSSize(width: bounds.minW, height: bounds.minW)
                window.maxSize = NSSize(width: bounds.maxW, height: bounds.visible.height)
                if formChanged {
                    let w = min(bounds.maxW, max(bounds.minW, rememberedCoverWidth))
                    let targetSize: NSSize
                    if style.form == .cover {
                        targetSize = NSSize(width: w, height: w)
                    } else {
                        let panelH = max(w, rememberedPanelHeight)
                        targetSize = NSSize(width: w, height: min(bounds.visible.height, w + panelH))
                    }
                    if !window.inLiveResize {
                        setFrame(on: window, size: targetSize, visible: bounds.visible,
                                            animated: shouldAnimate)
                    }
                }
            }
            lastForm = style.form
        }

        func screenBounds(for window: NSWindow) -> MiniPlayerScreenBounds {
            let screen = window.screen ?? NSScreen.main
            return MiniPlayerScreenBounds(screenWidth: screen?.frame.width ?? 1440,
                                          visible: screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900))
        }

        func willStartLiveResize(window: NSWindow) {
            let bounds = screenBounds(for: window)
            resizeStartFrame = window.frame
            lastLiveWidth = window.frame.width
            let distToBottom = abs(window.frame.minY - bounds.visible.minY)
            let distToTop = abs(bounds.visible.maxY - window.frame.maxY)
            isBottomAnchored = distToBottom < distToTop
            if style?.form == .coverWithPanel {
                rememberedPanelHeight = max(window.frame.width * 0.5, window.frame.height - window.frame.width)
            }
        }

        func didResize(window: NSWindow) {
            guard !isApplyingFrame, window.inLiveResize, isBottomAnchored,
                  let start = resizeStartFrame, abs(window.frame.minY - start.minY) > 0.5 else { return }
            let bounds = screenBounds(for: window)
            isApplyingFrame = true
            defer { isApplyingFrame = false }
            let frame = window.frame
            let y = max(bounds.visible.minY, min(bounds.visible.maxY - frame.height, start.minY))
            if abs(frame.minY - y) > 0.5 {
                window.setFrameOrigin(NSPoint(x: frame.minX, y: y))
            }
        }

        func willResize(window: NSWindow, to proposed: NSSize) -> NSSize {
            guard let style, !isApplyingFrame else { return proposed }
            if style.form == .strip { return MiniPlayerForm.strip.size }

            let bounds = screenBounds(for: window)
            let w = min(bounds.maxW, max(bounds.minW, proposed.width.rounded()))
            let maxH: CGFloat
            if let start = resizeStartFrame {
                let available = isBottomAnchored ? bounds.visible.maxY - start.minY : start.maxY - bounds.visible.minY
                maxH = min(bounds.visible.height, max(w, available))
            } else {
                maxH = bounds.visible.height
            }

            let widthChanged = abs(w - lastLiveWidth) > 0.5
            lastLiveWidth = w

            if style.form == .cover {
                if widthChanged {
                    return NSSize(width: w, height: w)
                }
                let h = min(maxH, max(w, proposed.height.rounded()))
                if h > w + 44 {
                    rememberedCoverWidth = w
                    rememberedPanelHeight = max(w, h - w)
                    style.onFormChange(.coverWithPanel)
                }
                return NSSize(width: w, height: h)
            } else {
                if widthChanged {
                    let h = min(maxH, max(w, (w + rememberedPanelHeight).rounded()))
                    return NSSize(width: w, height: h)
                }
                let h = min(maxH, max(w, proposed.height.rounded()))
                return NSSize(width: w, height: h)
            }
        }

        func didEndLiveResize(window: NSWindow) {
            resizeStartFrame = nil
            guard let style, style.form != .strip else { return }
            let bounds = screenBounds(for: window)
            let w = min(bounds.maxW, max(bounds.minW, window.frame.width.rounded()))
            rememberedCoverWidth = w

            let panelH = window.frame.height - w
            if style.form == .coverWithPanel && panelH < w * 0.5 {
                // This resize owns the snap. The SwiftUI update must not start another frame animation.
                lastForm = .cover
                style.onFormChange(.cover)
                snapHeight(on: window, width: w, height: w)
            } else if style.form == .cover && abs(window.frame.height - w) > 1 {
                snapHeight(on: window, width: w, height: w)
            } else if style.form == .coverWithPanel {
                let minTallH = min(bounds.visible.height, w * 2)
                if window.frame.height < minTallH {
                    snapHeight(on: window, width: w, height: minTallH)
                    rememberedPanelHeight = minTallH - w
                } else {
                    rememberedPanelHeight = panelH
                }
            }
        }

        private func snapHeight(on window: NSWindow, width: CGFloat, height: CGFloat) {
            setFrame(on: window, size: NSSize(width: width, height: height), visible: screenBounds(for: window).visible,
                     animated: style?.reduceMotion == false, anchorBottom: isBottomAnchored)
        }

        private func setFrame(on window: NSWindow, size: NSSize, visible: NSRect, animated: Bool,
                              anchorBottom: Bool = false) {
            isApplyingFrame = true
            defer { isApplyingFrame = false }
            let old = window.frame
            var x = old.maxX - size.width
            var y = anchorBottom ? old.minY : old.maxY - size.height
            x = min(visible.maxX - size.width, max(visible.minX, x))
            y = min(visible.maxY - size.height, max(visible.minY, y))
            let target = NSRect(x: x, y: y, width: size.width, height: size.height)
            guard target != old else { return }
            if animated {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.28
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    window.animator().setFrame(target, display: true)
                }
            } else {
                window.setFrame(target, display: true, animate: false)
            }
        }
    }
}

struct MiniPlayerScreenBounds {
    static let minimumWidth: CGFloat = 260
    let minW: CGFloat
    let maxW: CGFloat
    let visible: NSRect

    init(screenWidth: CGFloat, visible: NSRect) {
        self.visible = visible
        minW = max(Self.minimumWidth, (screenWidth * 0.10).rounded())
        maxW = max(minW, (screenWidth * 0.20).rounded())
    }
}

/// Retained NSWindowDelegate proxy that enforces Mini Player resize constraints and forwards
/// all other delegate messages to SwiftUI's original window delegate.
@MainActor
private final class ResizeDelegateProxy: NSObject, NSWindowDelegate {
    private weak var hook: MiniPlayerWindowStyle.Hook?
    nonisolated(unsafe) private weak var originalDelegate: (any NSWindowDelegate)?

    init(hook: MiniPlayerWindowStyle.Hook, forwardingTo delegate: (any NSWindowDelegate)?) {
        self.hook = hook
        self.originalDelegate = delegate
    }

    /// The window outlives this (SwiftUI shows it again when the mini player reopens), so its own delegate goes back.
    func detach(from window: NSWindow?) {
        hook = nil
        if window?.delegate === self { window?.delegate = originalDelegate }
    }

    override func responds(to aSelector: Selector!) -> Bool {
        if super.responds(to: aSelector) { return true }
        return originalDelegate?.responds(to: aSelector) ?? false
    }

    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        if super.responds(to: aSelector) { return self }
        if let originalDelegate, originalDelegate.responds(to: aSelector) { return originalDelegate }
        return super.forwardingTarget(for: aSelector)
    }

    func windowWillStartLiveResize(_ notification: Notification) {
        if let window = notification.object as? NSWindow {
            hook?.willStartLiveResize(window: window)
        }
        originalDelegate?.windowWillStartLiveResize?(notification)
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        let adjusted = hook?.willResize(window: sender, to: frameSize) ?? frameSize
        return originalDelegate?.windowWillResize?(sender, to: adjusted) ?? adjusted
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        if let window = notification.object as? NSWindow {
            hook?.didEndLiveResize(window: window)
        }
        originalDelegate?.windowDidEndLiveResize?(notification)
    }

    func windowDidResize(_ notification: Notification) {
        if let window = notification.object as? NSWindow {
            hook?.didResize(window: window)
        }
        originalDelegate?.windowDidResize?(notification)
    }

    func windowDidChangeScreen(_ notification: Notification) {
        hook?.apply(formChanged: false)
        originalDelegate?.windowDidChangeScreen?(notification)
    }

    func windowDidMove(_ notification: Notification) {
        originalDelegate?.windowDidMove?(notification)
    }

    func windowWillClose(_ notification: Notification) {
        originalDelegate?.windowWillClose?(notification)
    }
}
