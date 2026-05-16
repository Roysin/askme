import SwiftUI
import AppKit

@main
struct AskMeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, @unchecked Sendable {
    private var overlayPanel: OverlayPanel?
    private var contentView: ContentView?
    private var hotKeyManager: HotKeyManager?
    private var isPanelVisible = false
    private var isPinned = false
    private var isProgrammaticMove = false

    private let storage = SessionStorage()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        var contentView = ContentView()
        contentView.onPinChange = { [weak self] pinned in
            self?.isPinned = pinned
        }
        contentView.onResetPosition = { [weak self] in
            self?.resetPanelPosition()
        }
        contentView.onDragEnded = { [weak self] in
            self?.snapToEdgeIfNeeded()
        }
        self.contentView = contentView

        let hostingView = NSHostingView(rootView: contentView)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.layer?.cornerRadius = 14

        let visualEffect = NSVisualEffectView()
        visualEffect.material = .hudWindow
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 14
        visualEffect.layer?.masksToBounds = true

        hostingView.frame = visualEffect.bounds
        hostingView.autoresizingMask = [.width, .height]
        visualEffect.addSubview(hostingView)

        let panel = OverlayPanel(contentView: visualEffect)
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.delegate = self
        self.overlayPanel = panel

        // Restore saved position
        restorePanelPosition()

        // Handle Esc key
        panel.onClose = { [weak self] in
            Task { @MainActor in
                self?.closePanel()
            }
        }

        // Handle click outside
        NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.closePanel()
            }
        }

        // Save position when panel moves (by user drag)
        NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            self?.savePanelPosition()
        }

        hotKeyManager = HotKeyManager(eventHandler: { [weak self] in
            Task { @MainActor in
                self?.togglePanel()
            }
        })
        _ = hotKeyManager?.register()
    }

    // MARK: - Panel Position

    private func restorePanelPosition() {
        guard let panel = overlayPanel else { return }
        let config = storage.loadConfig()

        if let x = config.panelX, let y = config.panelY {
            let savedPoint = CGPoint(x: x, y: y)
            // Clamp to visible screen
            if let screen = panel.screen ?? NSScreen.main {
                let visible = screen.visibleFrame
                let clamped = CGPoint(
                    x: max(visible.minX, min(savedPoint.x, visible.maxX - panel.frame.width)),
                    y: max(visible.minY, min(savedPoint.y, visible.maxY - 80))
                )
                isProgrammaticMove = true
                panel.setFrameOrigin(clamped)
                isProgrammaticMove = false
            } else {
                panel.setFrameOrigin(savedPoint)
            }
        }
    }

    private func savePanelPosition() {
        guard !isProgrammaticMove, let panel = overlayPanel else { return }
        var config = storage.loadConfig()
        config.panelX = Double(panel.frame.origin.x)
        config.panelY = Double(panel.frame.origin.y)
        storage.saveConfig(config)
    }

    /// Snap panel to edge/center if within threshold or past screen edge.
    private func snapToEdgeIfNeeded() {
        guard let panel = overlayPanel, let screen = panel.screen ?? NSScreen.main else { return }
        let threshold: CGFloat = 100
        let visible = screen.visibleFrame
        let frame = panel.frame

        // Detect edges the panel is near or past
        let nearLeft = frame.minX <= visible.minX + threshold
        let nearRight = frame.maxX >= visible.maxX - threshold
        let nearTop = frame.maxY >= visible.maxY - threshold
        let nearBottom = frame.minY <= visible.minY + threshold
        guard nearLeft || nearRight || nearTop || nearBottom else { return }

        var newX = frame.origin.x
        var newY = frame.origin.y

        // High priority: edge-center snaps
        if nearLeft && abs(frame.midY - visible.midY) < 60 {
            newX = visible.minX
            newY = visible.midY - frame.height / 2
        } else if nearRight && abs(frame.midY - visible.midY) < 60 {
            newX = visible.maxX - frame.width
            newY = visible.midY - frame.height / 2
        } else if nearTop && abs(frame.midX - visible.midX) < 60 {
            newY = visible.maxY - frame.height
            newX = visible.midX - frame.width / 2
        } else if nearBottom && abs(frame.midX - visible.midX) < 60 {
            newY = visible.minY
            newX = visible.midX - frame.width / 2
        } else {
            // Corner and basic edge snaps
            if nearLeft { newX = visible.minX }
            if nearRight { newX = visible.maxX - frame.width }
            if nearTop { newY = visible.maxY - frame.height }
            if nearBottom { newY = visible.minY }
        }

        // Skip if delta is negligible
        let dx = abs(newX - frame.origin.x)
        let dy = abs(newY - frame.origin.y)
        guard dx > 2 || dy > 2 else { return }

        isProgrammaticMove = true
        var newFrame = frame
        newFrame.origin = CGPoint(x: newX, y: newY)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = min(0.25, Double(max(dx, dy) / 600))
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(newFrame, display: true)
        }
        isProgrammaticMove = false

        // Save snapped position
        var config = storage.loadConfig()
        config.panelX = Double(newX)
        config.panelY = Double(newY)
        storage.saveConfig(config)
    }

    private func resetPanelPosition() {
        guard let panel = overlayPanel else { return }
        isProgrammaticMove = true
        panel.recenter()
        isProgrammaticMove = false
        // Clear saved position
        var config = storage.loadConfig()
        config.panelX = nil
        config.panelY = nil
        storage.saveConfig(config)
    }

    // MARK: - Panel Lifecycle

    @MainActor
    private func closePanel() {
        guard !isPinned, isPanelVisible else { return }
        isPanelVisible = false
        contentView?.closeAndSave()
        overlayPanel?.orderOut(nil)
        NSApp.hide(nil)
    }

    @MainActor
    private func togglePanel() {
        guard let panel = overlayPanel else { return }

        if isPanelVisible {
            isPanelVisible = false
            contentView?.closeAndSave()
            panel.orderOut(nil)
            NSApp.hide(nil)
        } else {
            // Ensure panel is on screen
            ensureOnScreen(panel)
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            isPanelVisible = true
            contentView?.resetAndFocus()
        }
    }

    private func ensureOnScreen(_ panel: NSPanel) {
        guard let screen = panel.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let frame = panel.frame
        var origin = frame.origin

        // Clamp to visible area
        origin.x = max(visible.minX, min(origin.x, visible.maxX - frame.width))
        origin.y = max(visible.minY, min(origin.y, visible.maxY - 80))

        if origin != frame.origin {
            panel.setFrameOrigin(origin)
        }
    }
}

// MARK: - NSWindowDelegate

extension AppDelegate: NSWindowDelegate {
    func windowDidResignKey(_ notification: Notification) {
        // Already handled via NotificationCenter observer
    }
}
