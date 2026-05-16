import AppKit
import SwiftUI

/// Tracks whether the ScrollView is scrolled near the bottom.
/// Reports position info to the debug console.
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
        private weak var clipView: NSClipView?
        private weak var scrollView: NSScrollView?

        init(isAtBottom: Binding<Bool>) {
            self._isAtBottom = isAtBottom
        }

        deinit {
            if let cv = clipView {
                NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: cv)
            }
        }

        func findClipView(from view: NSView) {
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
                    updateIsAtBottom()
                    fputs("[askme-scroll] found NSScrollView, docH=\(sv.documentView?.frame.height ?? 0) clipH=\(cv.frame.height) boundsY=\(cv.bounds.minY)\n", stderr)
                    return
                }
                current = v.superview
            }
            fputs("[askme-scroll] ❌ NSScrollView NOT found in superview chain\n", stderr)
        }

        var _boundsChangeCount = 0

        @objc private func boundsDidChange(_ n: Notification) {
            updateIsAtBottom()
            if _boundsChangeCount % 5 == 0 {
                guard let cv = clipView, let sv = scrollView else { return }
                let docH = sv.documentView?.frame.height ?? 0
                let clipH = cv.frame.height
                let maxY = max(0, docH - clipH)
                fputs("[askme-scroll] bounds: y=\(Int(cv.bounds.minY))/\(Int(maxY)) isAtBottom=\(isAtBottom)\n", stderr)
            }
            _boundsChangeCount += 1
        }

        private func updateIsAtBottom() {
            guard let sv = scrollView else { return }
            let cv = sv.contentView
            let docH = sv.documentView?.frame.height ?? 0
            let clipH = cv.frame.height
            let maxY = max(0, docH - clipH)
            let atBottom = cv.bounds.minY >= maxY - 50
            if isAtBottom != atBottom {
                isAtBottom = atBottom
                fputs("[askme-scroll] isAtBottom → \(atBottom) (y=\(Int(cv.bounds.minY)) maxY=\(Int(maxY)))\n", stderr)
            }
        }
    }
}
