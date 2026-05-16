import AppKit
import SwiftUI

/// Tracks scroll position and provides AppKit-level scroll-to-bottom.
struct ScrollPositionTracker: NSViewRepresentable {
    @Binding var isAtBottom: Bool
    @Binding var scrollTrigger: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(isAtBottom: $isAtBottom)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        view.isHidden = true
        DispatchQueue.main.async {
            context.coordinator.attach(from: view)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard context.coordinator.lastTrigger != scrollTrigger else { return }
        context.coordinator.lastTrigger = scrollTrigger
        DispatchQueue.main.async {
            context.coordinator.scrollToBottom()
        }
    }

    final class Coordinator: NSObject, @unchecked Sendable {
        @Binding private var isAtBottom: Bool
        private weak var scrollView: NSScrollView?
        var lastTrigger = 0

        init(isAtBottom: Binding<Bool>) {
            self._isAtBottom = isAtBottom
        }

        deinit {
            if let sv = scrollView {
                NotificationCenter.default.removeObserver(
                    self, name: NSView.boundsDidChangeNotification, object: sv.contentView)
            }
        }

        func attach(from view: NSView) {
            var current: NSView? = view
            while let v = current {
                if let sv = v as? NSScrollView {
                    scrollView = sv
                    sv.contentView.postsBoundsChangedNotifications = true
                    NotificationCenter.default.addObserver(
                        self, selector: #selector(boundsDidChange),
                        name: NSView.boundsDidChangeNotification, object: sv.contentView)
                    updateAtBottom()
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
        }

        @objc private func boundsDidChange(_ n: Notification) {
            guard let sv = scrollView else { return }
            let cv = sv.contentView
            let docH = sv.documentView?.frame.height ?? 0
            let clipH = cv.frame.height
            let maxY = max(0, docH - clipH)
            let atBottom = cv.bounds.minY >= maxY - 50
            if isAtBottom != atBottom {
                isAtBottom = atBottom
            }
        }

        private func updateAtBottom() {
            guard let sv = scrollView else { return }
            let cv = sv.contentView
            let docH = sv.documentView?.frame.height ?? 0
            let clipH = cv.frame.height
            let maxY = max(0, docH - clipH)
            isAtBottom = cv.bounds.minY >= maxY - 50
        }
    }
}
