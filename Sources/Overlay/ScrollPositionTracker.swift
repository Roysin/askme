import AppKit
import SwiftUI
import OSLog

private let scrollLog = Logger(subsystem: "com.baolisongshu.askme", category: "scroll")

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
        scrollLog.debug("updateNSView: trigger=\(self.scrollTrigger) lastTrigger=\(context.coordinator.lastTrigger)")
        context.coordinator.lastTrigger = scrollTrigger
        // Fire on next tick — layout is already complete (no withAnimation)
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
                    scrollLog.debug("attach: found NSScrollView, isAtBottom=\(self.isAtBottom)")
                    return
                }
                current = v.superview
            }
            scrollLog.warning("attach: NSScrollView NOT FOUND")
        }

        func scrollToBottom() {
            guard let sv = scrollView else {
                scrollLog.warning("scrollToBottom: scrollView is nil")
                return
            }
            scrollToBottomLoop(sv: sv, prevDocH: 0, remainingRetries: 5)
        }

        private func scrollToBottomLoop(sv: NSScrollView, prevDocH: CGFloat, remainingRetries: Int) {
            guard remainingRetries > 0 else {
                scrollLog.debug("scrollToBottom: out of retries")
                return
            }

            let cv = sv.contentView
            let clipH = cv.frame.height
            let docH = sv.documentView?.frame.height ?? 0
            let maxY = max(0, docH - clipH)

            scrollLog.debug("scrollToBottom: docH=\(docH) prev=\(prevDocH) retries=\(remainingRetries) bounds.minY=\(cv.bounds.minY)")
            cv.scroll(to: NSPoint(x: 0, y: maxY))
            sv.reflectScrolledClipView(cv)

            // Wait for LazyVStack layout to settle after the scroll
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                let newDocH = sv.documentView?.frame.height ?? 0
                if abs(newDocH - docH) > 1 {
                    // docH changed → LazyVStack loaded more → need another pass
                    self.scrollToBottomLoop(sv: sv, prevDocH: docH, remainingRetries: remainingRetries - 1)
                } else if prevDocH > 0 && abs(docH - prevDocH) > 1 {
                    // docH changed from the retry before last but same as last → need one more to confirm
                    self.scrollToBottomLoop(sv: sv, prevDocH: docH, remainingRetries: remainingRetries - 1)
                } else {
                    scrollLog.debug("scrollToBottom: stable docH=\(docH) y=\(cv.bounds.minY)")
                }
            }
        }

        @objc private func boundsDidChange(_ n: Notification) {
            guard let sv = scrollView else { return }
            let cv = sv.contentView
            let docH = sv.documentView?.frame.height ?? 0
            let clipH = cv.frame.height
            let maxY = max(0, docH - clipH)
            let atBottom = cv.bounds.minY >= maxY - 50
            if isAtBottom != atBottom {
                scrollLog.debug("boundsDidChange: isAtBottom \(self.isAtBottom) -> \(atBottom)  bounds.minY=\(cv.bounds.minY) docH=\(docH) clipH=\(clipH) maxY=\(maxY)")
                // Defer to avoid modifying @Binding during SwiftUI layout pass
                DispatchQueue.main.async {
                    self.isAtBottom = atBottom
                }
            }
        }

        private func updateAtBottom() {
            guard let sv = scrollView else { return }
            let cv = sv.contentView
            let docH = sv.documentView?.frame.height ?? 0
            let clipH = cv.frame.height
            let maxY = max(0, docH - clipH)
            let atBottom = cv.bounds.minY >= maxY - 50
            scrollLog.debug("updateAtBottom: initial isAtBottom=\(atBottom) bounds.minY=\(cv.bounds.minY) docH=\(docH) clipH=\(clipH) maxY=\(maxY)")
            // Defer to avoid modifying @Binding during SwiftUI layout pass
            DispatchQueue.main.async {
                self.isAtBottom = atBottom
            }
        }
    }
}
