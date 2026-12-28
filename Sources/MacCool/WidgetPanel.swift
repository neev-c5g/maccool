import AppKit
import SwiftUI

/// The window under the menu bar item. SwiftUI's own (`MenuBarExtra`) keeps its old height when the
/// content shrinks, so this one follows the content itself, with its top edge fixed to the menu bar.
final class WidgetPanel: NSPanel {
    private static let gap: CGFloat = 5
    private static let cornerRadius: CGFloat = 12

    private let host: NSHostingController<AnyView>
    private let anchor: NSRect
    private let visibleArea: NSRect
    private var frameObserver: CFRunLoopObserver?
    var onCancel: () -> Void = {}

    /// `anchor` is the menu bar item's frame on `screen`.
    init(content: some View, anchor: NSRect, screen: NSScreen) {
        host = NSHostingController(rootView: AnyView(content))
        host.sizingOptions = .intrinsicContentSize
        self.anchor = anchor
        visibleArea = screen.visibleFrame
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)

        level = .popUpMenu
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none

        let background = NSVisualEffectView()
        background.material = .popover
        background.state = .active
        background.maskImage = Self.roundedMask
        contentView = background
        host.view.autoresizingMask = [.width, .height]
        host.view.frame = background.bounds
        background.addSubview(host.view)

        fitToContent()
        // Core Animation draws at the end of each run loop pass (order 2,000,000). Matching the
        // window to its content just before that puts both changes into the same frame.
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 1_000_000) {
            [weak self] _, _ in MainActor.assumeIsolated { self?.fitToContent() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        frameObserver = observer
    }

    override func orderOut(_ sender: Any?) {
        if let frameObserver { CFRunLoopObserverInvalidate(frameObserver) }
        frameObserver = nil
        super.orderOut(sender)
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel() }

    private func fitToContent() {
        let ideal = host.view.fittingSize
        let top = min(anchor.minY, visibleArea.maxY) - Self.gap
        let height = min(ideal.height, top - visibleArea.minY - Self.gap)
        let x = min(max(anchor.minX, visibleArea.minX + Self.gap), visibleArea.maxX - ideal.width - Self.gap)
        let new = NSRect(x: x, y: top - height, width: ideal.width, height: height)
        guard new != frame, height > 0 else { return }
        setFrame(new, display: true)
        invalidateShadow()
    }

    private static let roundedMask: NSImage = {
        let side = cornerRadius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius)
        image.resizingMode = .stretch
        return image
    }()
}
