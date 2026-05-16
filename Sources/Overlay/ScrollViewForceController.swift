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
            context.coordinator.findClipView(from: view)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Coordinator: NSObject, @unchecked Sendable {
        @Binding private var isAtBottom: Bool

        init(isAtBottom: Binding<Bool>) {
            self._isAtBottom = isAtBottom
        }

        deinit {
            if let cv = clipView {
                NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: cv)
            }
        }

        private weak var clipView: NSClipView?

        func findClipView(from view: NSView) {
            var current: NSView? = view
            while let v = current {
                if let sv = v as? NSScrollView {
                    let cv = sv.contentView
                    self.clipView = cv
                    cv.postsBoundsChangedNotifications = true
                    NotificationCenter.default.addObserver(
                        self,
                        selector: #selector(boundsDidChange),
                        name: NSView.boundsDidChangeNotification,
                        object: cv
                    )
                    updateIsAtBottom(cv, sv: sv)
                    return
                }
                current = v.superview
            }
        }

        @objc private func boundsDidChange(_ n: Notification) {
            guard let cv = n.object as? NSClipView, let sv = cv.superview as? NSScrollView else { return }
            updateIsAtBottom(cv, sv: sv)
        }

        private func updateIsAtBottom(_ cv: NSClipView, sv: NSScrollView) {
            let docH = sv.documentView?.frame.height ?? 0
            let clipH = cv.frame.height
            let maxY = max(0, docH - clipH)
            isAtBottom = cv.bounds.minY >= maxY - 50
        }
    }
}
