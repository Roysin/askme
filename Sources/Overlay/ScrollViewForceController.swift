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
        DispatchQueue.main.async {
            context.coordinator.findScrollView(from: view)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        let prev = context.coordinator.prevScrollTrigger
        context.coordinator.prevScrollTrigger = scrollTrigger
        guard scrollTrigger != prev else { return }

        let sv = context.coordinator.scrollView
        if sv == nil || sv?.window == nil {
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
            removeScrollObserver()
        }

        // MARK: - Find NSScrollView

        func findScrollView(from view: NSView) {
            // Method 1: walk superview chain up from this view
            var current: NSView? = view
            while let v = current {
                if let sv = v as? NSScrollView {
                    setupScrollView(sv)
                    return
                }
                current = v.superview
            }

            // Method 2: recursive search from window content view
            guard let window = view.window,
                  let root = window.contentView else { return }
            findNSScrollView(in: root)
        }

        private func findNSScrollView(in view: NSView) {
            if let sv = view as? NSScrollView {
                setupScrollView(sv)
                return
            }
            for subview in view.subviews {
                findNSScrollView(in: subview)
            }
        }

        private func setupScrollView(_ sv: NSScrollView) {
            scrollView = sv
            sv.contentView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(boundsDidChange),
                name: NSView.boundsDidChangeNotification,
                object: sv.contentView
            )
            updateIsAtBottom()
        }

        private func removeScrollObserver() {
            if let cv = scrollView?.contentView {
                NotificationCenter.default.removeObserver(
                    self,
                    name: NSView.boundsDidChangeNotification,
                    object: cv
                )
            }
        }

        // MARK: - Scroll

        func scrollToBottom() {
            guard let sv = scrollView else { return }
            sv.scrollToEndOfDocument(nil)
        }

        // MARK: - Bounds tracking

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
