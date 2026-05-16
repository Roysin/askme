import AppKit
import SwiftUI

/// Bridges AppKit's NSScrollView into SwiftUI to force scroll-to-bottom
/// regardless of user interaction state (unlike SwiftUI's ScrollViewReader.scrollTo,
/// which silently fails after the user has manually scrolled).
struct ScrollViewForceController: NSViewRepresentable {
    @Binding var isAtBottom: Bool
    let scrollTrigger: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(isAtBottom: $isAtBottom)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        // Defer finding the scroll view until the view is in the window
        DispatchQueue.main.async {
            context.coordinator.findScrollView(from: view)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        let prev = context.coordinator.prevScrollTrigger
        context.coordinator.prevScrollTrigger = scrollTrigger
        guard scrollTrigger != prev else { return }

        if context.coordinator.scrollView?.window == nil {
            context.coordinator.findScrollView(from: nsView)
        }
        context.coordinator.scrollToBottom()
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, @unchecked Sendable {
        @Binding private var isAtBottom: Bool
        weak var scrollView: NSScrollView?
        var prevScrollTrigger = 0

        init(isAtBottom: Binding<Bool>) {
            self._isAtBottom = isAtBottom
        }

        deinit {
            if let cv = scrollView?.contentView {
                NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: cv)
            }
        }

        func findScrollView(from view: NSView) {
            // Walk up the superview chain from this placeholder view
            // to find the enclosing NSScrollView.
            // Our NSView is inside the ScrollView's content hierarchy, so
            // the chain should be: view → ... → NSHostingView → NSClipView → NSScrollView
            var current: NSView? = view
            while let v = current {
                if let sv = v as? NSScrollView {
                    scrollView = sv
                    sv.contentView.postsBoundsChangedNotifications = true
                    NotificationCenter.default.addObserver(
                        self,
                        selector: #selector(boundsDidChange),
                        name: NSView.boundsDidChangeNotification,
                        object: sv.contentView
                    )
                    updateIsAtBottom()
                    return
                }
                current = v.superview
            }
        }

        func scrollToBottom() {
            guard let sv = scrollView else { return }
            let cv = sv.contentView
            let docH = sv.documentView?.frame.height ?? 0
            let clipH = cv.frame.height
            let maxY = max(0, docH - clipH)
            cv.scroll(to: NSPoint(x: 0, y: maxY))
            sv.reflectScrolledClipView(cv)
        }

        @objc private func boundsDidChange(_ notification: Notification) {
            updateIsAtBottom()
        }

        private func updateIsAtBottom() {
            guard let sv = scrollView else { return }
            let cv = sv.contentView
            let docH = sv.documentView?.frame.height ?? 0
            let clipH = cv.frame.height
            let maxY = max(0, docH - clipH)
            let threshold: CGFloat = 50
            isAtBottom = cv.bounds.minY >= maxY - threshold
        }
    }
}
