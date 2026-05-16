import AppKit
import SwiftUI

/// Tracks whether the ScrollView is scrolled near the bottom.
struct ScrollPositionTracker: NSViewRepresentable {
    @Binding var isAtBottom: Bool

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

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Coordinator: NSObject, @unchecked Sendable {
        @Binding private var isAtBottom: Bool
        private weak var clipView: NSClipView?
        private weak var scrollView: NSScrollView?

        init(isAtBottom: Binding<Bool>) {
            self._isAtBottom = isAtBottom
        }

        deinit {
            remove()
        }

        func attach(from view: NSView) {
            var current: NSView? = view
            while let v = current {
                if let sv = v as? NSScrollView {
                    scrollView = sv
                    let cv = sv.contentView
                    clipView = cv
                    cv.postsBoundsChangedNotifications = true
                    NotificationCenter.default.addObserver(
                        self,
                        selector: #selector(boundsDidChange),
                        name: NSView.boundsDidChangeNotification,
                        object: cv
                    )
                    updateAtBottom()
                    return
                }
                current = v.superview
            }
        }

        private func remove() {
            if let cv = clipView {
                NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: cv)
            }
        }

        @objc private func boundsDidChange(_ n: Notification) {
            updateAtBottom()
        }

        private func updateAtBottom() {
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
    }
}
