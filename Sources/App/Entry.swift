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
        // Kill other instances (last one wins)
        let bundleID = Bundle.main.bundleIdentifier ?? "com.baolisongshu.askme"
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
            if app != NSRunningApplication.current {
                app.terminate()
            }
        }

        NSApp.setActivationPolicy(.accessory)

        var contentView = ContentView()
        contentView.onPinChange = { [weak self] pinned in
            self?.isPinned = pinned
        }
        contentView.onResetPosition = { [weak self] in
            self?.resetPanelPosition()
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

    private var lastPositionSave: Date = .distantPast

    private func savePanelPosition() {
        guard !isProgrammaticMove, let panel = overlayPanel else { return }
        // Throttle: don't save more than once per 500ms during drag
        guard Date().timeIntervalSince(lastPositionSave) > 0.5 else { return }
        lastPositionSave = Date()
        var config = storage.loadConfig()
        config.panelX = Double(panel.frame.origin.x)
        config.panelY = Double(panel.frame.origin.y)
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
