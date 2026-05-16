import AppKit
import SwiftUI

final class OverlayPanel: NSPanel {
    var onClose: (() -> Void)?

    convenience init(contentView: NSView) {
        let rect = Self.centeredRect(width: 680, height: 500)
        self.init(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isOpaque = false
        self.backgroundColor = NSColor.clear
        self.hasShadow = true
        self.hidesOnDeactivate = false
        self.contentView = contentView
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    // MARK: - Snap During Drag

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        let proposed = super.constrainFrameRect(frameRect, to: screen)
        guard let screen = screen ?? NSScreen.main else { return proposed }

        let threshold: CGFloat = 100
        let centerThreshold: CGFloat = 30
        let visible = screen.visibleFrame
        var snapped = proposed

        let nearLeft = proposed.minX <= visible.minX + threshold
        let nearRight = proposed.maxX >= visible.maxX - threshold
        let nearTop = proposed.maxY >= visible.maxY - threshold
        let nearBottom = proposed.minY <= visible.minY + threshold

        guard nearLeft || nearRight || nearTop || nearBottom else { return proposed }

        let midXDist = abs(proposed.midX - visible.midX)
        let midYDist = abs(proposed.midY - visible.midY)

        // Edge-center snaps (higher priority)
        if nearLeft && midYDist < centerThreshold {
            snapped.origin.x = visible.minX
            snapped.origin.y = visible.midY - snapped.height / 2
        } else if nearRight && midYDist < centerThreshold {
            snapped.origin.x = visible.maxX - snapped.width
            snapped.origin.y = visible.midY - snapped.height / 2
        } else if nearTop && midXDist < centerThreshold {
            snapped.origin.y = visible.maxY - snapped.height
            snapped.origin.x = visible.midX - snapped.width / 2
        } else if nearBottom && midXDist < centerThreshold {
            snapped.origin.y = visible.minY
            snapped.origin.x = visible.midX - snapped.width / 2
        } else {
            // Corner and basic edge snaps
            if nearLeft { snapped.origin.x = visible.minX }
            if nearRight { snapped.origin.x = visible.maxX - snapped.width }
            if nearTop { snapped.origin.y = visible.maxY - snapped.height }
            if nearBottom { snapped.origin.y = visible.minY }
        }

        return snapped
    }

    // MARK: - Esc

    override func cancelOperation(_ sender: Any?) {
        onClose?()
    }

    // MARK: - Position

    static func centeredRect(width: CGFloat, height: CGFloat) -> NSRect {
        guard let screen = NSScreen.main?.visibleFrame else {
            return NSRect(x: 0, y: 0, width: width, height: height)
        }
        let x = screen.midX - width / 2
        let y = screen.midY - height / 2 + 80
        return NSRect(x: x, y: y, width: width, height: height)
    }

    func recenter() {
        setFrame(Self.centeredRect(width: frame.width, height: frame.height), display: true)
    }
}
