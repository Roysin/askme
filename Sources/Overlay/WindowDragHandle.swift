import AppKit
import SwiftUI

/// A transparent NSView that makes the window draggable from any area it covers.
final class DragHandleView: NSView {
    var onDragEnded: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
        onDragEnded?()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

/// Add as background/overlay to any SwiftUI view to make it a window drag region.
struct WindowDragHandle: NSViewRepresentable {
    var onDragEnded: (() -> Void)?

    func makeNSView(context: Context) -> NSView {
        let view = DragHandleView()
        view.onDragEnded = onDragEnded
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
