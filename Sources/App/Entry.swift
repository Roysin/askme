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
    private var overlayContentView: ContentView?
    private var hotKeyManager: HotKeyManager?
    private var isPanelVisible = false
    private var isPinned = false
    private var isProgrammaticMove = false

    private var isWindowMode = false
    private var normalWindow: NSWindow?
    private var overlayHostingView: NSHostingView<ContentView>?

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

        // Setup overlay panel
        var overlayCV = makeContentView()
        overlayCV.onEscPressed = nil  // Esc in overlay: just save and hide
        self.overlayContentView = overlayCV

        let hostingView = NSHostingView(rootView: overlayCV)
        self.overlayHostingView = hostingView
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

        // Handle click outside — only in overlay mode
        NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard !(self?.isWindowMode ?? false) else { return }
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
                self?.handleHotkey()
            }
        })
        _ = hotKeyManager?.register()
    }

    // MARK: - Content View Factory

    private func makeContentView(messages: [Message] = []) -> ContentView {
        var cv = ContentView(messages: messages)
        cv.onPinChange = { [weak self] pinned in
            guard let self else { return }
            isPinned = pinned
            if isWindowMode, let win = normalWindow {
                win.level = pinned ? .floating : .normal
            }
        }
        cv.onResetPosition = { [weak self] in
            self?.resetPanelPosition()
        }
        cv.onToggleMode = { [weak self] in
            Task { @MainActor in self?.toggleMode() }
        }
        cv.onEscPressed = { [weak self] in
            Task { @MainActor in
                guard let self, self.isWindowMode else { return }
                self.toggleMode()
            }
        }
        return cv
    }

    // MARK: - Hotkey

    @MainActor
    private func handleHotkey() {
        if isWindowMode {
            if let win = normalWindow, win.isVisible {
                win.orderOut(nil)
                NSApp.hide(nil)
            } else {
                normalWindow?.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            }
        } else {
            togglePanel()
        }
    }

    // MARK: - Mode Toggle

    @MainActor
    private func toggleMode() {
        if isWindowMode {
            // Switch to overlay
            normalWindow?.close()
            normalWindow = nil
            isWindowMode = false
            showOverlay()
        } else {
            // Switch to window
            hideOverlay()
            isWindowMode = true
            let win = createNormalWindow()
            normalWindow = win
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func createNormalWindow() -> NSWindow {
        // Both modes share MessageStore.shared — messages auto-transfer
        var cv = ContentView()
        cv.onPinChange = { [weak self] (pinned: Bool) in
            guard let self else { return }
            self.isPinned = pinned
            if isWindowMode, let win = normalWindow {
                win.level = pinned ? .floating : .normal
            }
        }
        cv.onResetPosition = { [weak self] in
            self?.resetPanelPosition()
        }
        cv.onToggleMode = { [weak self] in
            Task { @MainActor in self?.toggleMode() }
        }
        cv.onEscPressed = { [weak self] in
            Task { @MainActor in self?.toggleMode() }
        }

        guard let screen = NSScreen.main?.visibleFrame else {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 600),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered, defer: false
            )
            w.collectionBehavior = [.fullScreenPrimary, .fullScreenAuxiliary]
            w.contentView = NSHostingView(rootView: cv)
            w.appearance = NSAppearance(named: .darkAqua)
            return w
        }

        let width: CGFloat = min(520, screen.width / 3)
        let height: CGFloat = min(600, screen.height - 40)
        let x = screen.midX - width / 2
        let y = screen.midY - height / 2

        let win = NSWindow(
            contentRect: NSRect(x: x, y: y, width: width, height: height),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false
        )
        win.title = "askme"
        win.isReleasedWhenClosed = false
        win.collectionBehavior = [.fullScreenPrimary, .fullScreenAuxiliary]
        win.delegate = self
        win.contentView = NSHostingView(rootView: cv)
        win.appearance = NSAppearance(named: .darkAqua)
        return win
    }

    // MARK: - Panel Position

    private func restorePanelPosition() {
        guard let panel = overlayPanel else { return }
        let config = storage.loadConfig()

        if let x = config.panelX, let y = config.panelY {
            let savedPoint = CGPoint(x: x, y: y)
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
        guard Date().timeIntervalSince(lastPositionSave) > 0.5 else { return }
        lastPositionSave = Date()
        var config = storage.loadConfig()
        config.panelX = Double(panel.frame.origin.x)
        config.panelY = Double(panel.frame.origin.y)
        storage.saveConfig(config)
    }

    private func resetPanelPosition() {
        if isWindowMode, let win = normalWindow, let screen = win.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            let width: CGFloat = min(520, visible.width / 3)
            let height: CGFloat = min(600, visible.height - 40)
            let x = visible.midX - width / 2
            let y = visible.midY - height / 2
            win.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true, animate: true)
        } else if let panel = overlayPanel {
            isProgrammaticMove = true
            panel.recenter()
            isProgrammaticMove = false
            var config = storage.loadConfig()
            config.panelX = nil
            config.panelY = nil
            storage.saveConfig(config)
        }
    }

    // MARK: - Overlay Lifecycle

    @MainActor
    private func closePanel() {
        guard !isPinned, isPanelVisible else { return }
        hideOverlay()
    }

    @MainActor
    private func togglePanel() {
        if isPanelVisible { hideOverlay() }
        else { showOverlay() }
    }

    @MainActor
    private func showOverlay() {
        guard let panel = overlayPanel else { return }
        ensureOnScreen(panel)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        isPanelVisible = true
        // Only reset if no existing messages (first launch vs window restore)
        if MessageStore.shared.messages.isEmpty {
            overlayContentView?.resetAndFocus()
        }
    }

    @MainActor
    private func hideOverlay() {
        guard isPanelVisible else { return }
        isPanelVisible = false
        overlayContentView?.closeAndSave()
        overlayPanel?.orderOut(nil)
        NSApp.hide(nil)
    }

    private func ensureOnScreen(_ panel: NSPanel) {
        guard let screen = panel.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let frame = panel.frame
        var origin = frame.origin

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
        // Already handled via NotificationCenter observer for overlay
    }

    func windowWillClose(_ notification: Notification) {
        guard let win = notification.object as? NSWindow,
              win == normalWindow else { return }
        normalWindow = nil
        if isWindowMode {
            Task { @MainActor in
                isWindowMode = false
                showOverlay()
            }
        }
    }
}
