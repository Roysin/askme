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

    // Esc key closes the panel
    override func cancelOperation(_ sender: Any?) {
        onClose?()
    }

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
