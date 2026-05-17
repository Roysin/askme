# Window Mode Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Add a "window mode" toggle to the askme floating overlay, enabling the user to switch to a normal resizable macOS window with title bar.

**Architecture:** A `NSWindow` (titled, resizable) is created/destroyed on mode switch. Both modes share the same `ContentView`. `⌥Tab` dispatches to the active mode's window/panel. AppDelegate tracks `isWindowMode` and routes between `overlayPanel` and `normalWindow`.

**Tech Stack:** macOS 14.0+, Swift 6, SwiftUI + AppKit

---

## File Structure

```
Sources/
├── App/
│   └── Entry.swift              # ⊞ NormalWindow creation, mode toggle, ⌥Tab routing
└── Overlay/
    └── ContentView.swift         # ⊞ Mode toggle button, UI adaptations
```

---

### Task 1: ContentView — Mode toggle button + UI adaptations

**Files:**
- Modify: `Sources/Overlay/ContentView.swift`

- [ ] **Step 1: Add onToggleMode callback property**

Add after `onResetPosition`:
```swift
var onToggleMode: (() -> Void)?
```

- [ ] **Step 2: Add mode toggle button to top bar**

Add between Pin and Settings buttons:
```swift
// Mode toggle
Button(action: { onToggleMode?() }) {
    Image(systemName: "rectangle.lefthalf.filled")
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .frame(width: 26, height: 22)
}
.buttonStyle(.plain)
.help("切换到窗口模式")
```

---

### Task 2: Entry.swift — Window creation, mode routing, ⌥Tab dispatch

**Files:**
- Modify: `Sources/App/Entry.swift`

- [ ] **Step 1: Add window mode state and NormalWindow property**

```swift
private var isWindowMode = false
private var normalWindow: NSWindow?
```

- [ ] **Step 2: Wire onToggleMode callback**

After `onResetPosition`:
```swift
contentView.onToggleMode = { [weak self] in
    self?.toggleMode()
}
```

- [ ] **Step 3: Add toggleMode() method**

```swift
@MainActor
private func toggleMode() {
    if isWindowMode {
        // Switch to overlay mode
        normalWindow?.close()
        normalWindow = nil
        isWindowMode = false
        showOverlay()
    } else {
        // Switch to window mode
        hideOverlay()
        isWindowMode = true
        normalWindow = createNormalWindow()
        normalWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
```

- [ ] **Step 4: Add createNormalWindow() method**

```swift
private func createNormalWindow() -> NSWindow {
    let contentView = ContentView()
    contentView.onPinChange = { [weak self] pinned in
        self?.isPinned = pinned
    }
    contentView.onResetPosition = { [weak self] in
        self?.resetPanelPosition()
    }
    contentView.onToggleMode = { [weak self] in
        self?.toggleMode()
    }

    guard let screen = NSScreen.main?.visibleFrame else {
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false
        )
        w.contentView = NSHostingView(rootView: contentView)
        w.appearance = NSAppearance(named: .darkAqua)
        return w
    }

    let width: CGFloat = min(520, screen.width / 3)
    let height: CGFloat = 600
    let x = screen.minX
    let y = screen.minY + (screen.height - height) / 2

    let rect = NSRect(x: x, y: y, width: width, height: height)
    let win = NSWindow(
        contentRect: rect,
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered, defer: false
    )
    win.title = "askme"
    win.isReleasedWhenClosed = false
    win.delegate = self
    win.contentView = NSHostingView(rootView: contentView)
    win.appearance = NSAppearance(named: .darkAqua)
    return win
}
```

- [ ] **Step 5: Update overlay show/hide helpers**

Extract from `togglePanel`:
```swift
@MainActor
private func showOverlay() {
    guard let panel = overlayPanel else { return }
    ensureOnScreen(panel)
    panel.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    isPanelVisible = true
    contentView?.resetAndFocus()
}

@MainActor
private func hideOverlay() {
    guard isPanelVisible else { return }
    isPanelVisible = false
    contentView?.closeAndSave()
    overlayPanel?.orderOut(nil)
    NSApp.hide(nil)
}
```

- [ ] **Step 6: Update togglePanel() to use extracted helpers**

```swift
@MainActor
private func togglePanel() {
    if isPanelVisible { hideOverlay() }
    else { showOverlay() }
}
```

- [ ] **Step 7: Update ⌥Tab hotkey handler to dispatch by mode**

```swift
hotKeyManager = HotKeyManager(eventHandler: { [weak self] in
    Task { @MainActor in
        if self?.isWindowMode == true {
            if let win = self?.normalWindow, win.isVisible {
                win.orderOut(nil)
                NSApp.hide(nil)
            } else {
                self?.normalWindow?.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            }
        } else {
            self?.togglePanel()
        }
    }
})
```

- [ ] **Step 8: Handle window delegate — red button → switch back to overlay**

```swift
extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        guard let win = notification.object as? NSWindow,
              win == normalWindow else { return }
        Task { @MainActor in
            self.normalWindow = nil
            if isWindowMode {
                self.isWindowMode = false
                self.showOverlay()
            }
        }
    }
}
```

- [ ] **Step 9: Update closePanel() to save/hide overlay only**

```swift
@MainActor
private func closePanel() {
    guard !isPinned, isPanelVisible else { return }
    hideOverlay()
}
```

- [ ] **Step 10: Handle onExitCommand (Esc) in window mode**

In `ContentView`, the `onExitCommand` currently calls `closeAndSave()` which is in overlay mode. In window mode, `onExitCommand` should close the window (triggering windowWillClose → switch back to overlay).

Add window mode awareness to ContentView — the `onToggleMode` callback serves double duty since closing the window triggers the delegate.

Actually, in window mode, the `onExitCommand` in ContentView should also work. When user presses Esc in window mode, it should close the window.

```swift
// In ContentView body, update onExitCommand:
.onExitCommand {
    if let _ = onToggleMode {
        // If we're in window mode, Esc closes the window (switch back)
        // The onToggleMode callback is set for both modes
    }
    if !isPinned { closeAndSave() }
}
```

Wait, this is tricky because ContentView doesn't know about the mode. Let me add a `var onCloseWindow: (() -> Void)?` callback instead, which gets wired in Entry.swift.

Actually, I'll keep it simple: the `onToggleMode` callback can serve this purpose. When in window mode, pressing Esc triggers `onToggleMode` which switches back to overlay. The overlay's `onExitCommand` already calls `closeAndSave()` when not pinned.

Hmm, there's a conflict. Let me think about this differently:

The `.onExitCommand` handler in ContentView body:
```swift
.onExitCommand { if !isPinned { closeAndSave() } }
```

This is correct for overlay mode. For window mode, we want:
```swift
.onExitCommand {
    if !isPinned { closeAndSave() }
    onToggleMode?()  // Switch back to overlay
}
```

But we need to know if we're in window mode. Simplest approach:
- Add `var isWindowMode: Bool = false` as a property on ContentView
- Set it from AppDelegate when creating/updating the view
- Use it in `onExitCommand` to decide behavior

Actually, let me use a simpler approach: add a `var onEscPressed: (() -> Void)?` callback, and in window mode, AppDelegate wires this to switch back to overlay (saving first).

Let me update the ContentView:

```swift
var onEscPressed: (() -> Void)?

// Body:
.onExitCommand {
    if !isPinned { closeAndSave() }
    onEscPressed?()
}
```

And in Entry.swift:
- For window mode ContentView: `contentView.onEscPressed = { [weak self] in self?.toggleMode() }`
- For overlay mode ContentView: leave as nil (default behavior)

This is cleaner. Let me update the plan.

---

Actually wait, I need to simplify this. The ContentView already has `onExitCommand` that calls `closeAndSave()`. In window mode, pressing Esc should:
1. Save the session (same as overlay)
2. Close the window (switch back to overlay mode)

So I just need to add `onEscPressed` that gets called after `closeAndSave`.

---

Let me also think about whether we need to re-create ContentView for the NormalWindow. The spec says "switching destroys the previous mode's window and creates a fresh one". And for window mode, a fresh ContentView instance is fine since messages are stored in the ContentView's @State.

But wait — the overlay ContentView and the window ContentView are different instances. If the user has messages in the overlay and switches to window mode, those messages are lost (fresh ContentView). Is that the expected behavior?

The spec says "No state persistence across mode switches (position, size not saved)". The messages ARE saved to `~/.askme/sessions/*.md` when the panel is hidden (via `closeAndSave`). So when switching from overlay to window, the current session is saved, and the window starts fresh.

This is consistent with how the app works today: closing and re-opening the panel starts a new session.

OK, let me finalize the plan.

For Step 10, I'll add `onEscPressed` to ContentView and wire it in the window ContentView. For the overlay ContentView, leave it nil.

Hmm, but the ContentView struct is created once and stored. I need to set different callbacks for the two instances.

In `createNormalWindow()`:
```swift
contentView.onEscPressed = { [weak self] in
    self?.toggleMode()
}
```

In `applicationDidFinishLaunching()` (overlay):
```swift
// Don't set onEscPressed — overlay uses onExitCommand default behavior
```

And in ContentView body:
```swift
var onEscPressed: (() -> Void)?

.onExitCommand {
    if !isPinned { closeAndSave() }
    onEscPressed?()
}
```

Let me now write the full plan.<｜end▁of▁thinking｜>

<｜｜DSML｜｜tool_calls>
<｜｜DSML｜｜invoke name="Write">
<｜｜DSML｜｜parameter name="content" string="true"># Window Mode Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Add a "window mode" toggle to the askme floating overlay, enabling resizable window with title bar, left 1/3 screen default position.

**Architecture:** `NSWindow` (titled, resizable) created/destroyed on mode switch. Both modes share `ContentView`. `⌥Tab` routing dispatches to active mode (`overlayPanel` vs `normalWindow`). AppDelegate tracks `isWindowMode`.

**Tech Stack:** macOS 14.0+, Swift 6, SwiftUI + AppKit

---

## File Structure

```
Sources/
├── App/
│   └── Entry.swift              # NormalWindow creation, toggleMode(), ⌥Tab dispatch
└── Overlay/
    └── ContentView.swift         # Mode toggle button, onEscPressed callback
```

---

### Task 1: ContentView — Add mode toggle button + Esc callback

**Files:**
- Modify: `Sources/Overlay/ContentView.swift`

- [ ] **Step 1: Add callback properties**

After `onResetPosition`:
```swift
var onToggleMode: (() -> Void)?
var onEscPressed: (() -> Void)?
```

- [ ] **Step 2: Add mode toggle button to top bar**

Between the Pin button (line ~107 in current file) and Settings button:
```swift
// Window mode toggle
Button(action: { onToggleMode?() }) {
    Image(systemName: "rectangle.lefthalf.filled")
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .frame(width: 26, height: 22)
}
.buttonStyle(.plain)
.help("切换到窗口模式")
```

- [ ] **Step 3: Update onExitCommand**

Replace `.onExitCommand { if !isPinned { closeAndSave() } }` with:
```swift
.onExitCommand {
    if !isPinned { closeAndSave() }
    onEscPressed?()
}
```

---

### Task 2: Entry.swift — Window creation, mode routing, hotkey dispatch

**Files:**
- Modify: `Sources/App/Entry.swift`

- [ ] **Step 1: Add state and window properties**

After `private var isPinned = false`:
```swift
private var isWindowMode = false
private var normalWindow: NSWindow?
private var contentView: ContentView?
```

- [ ] **Step 2: Wire new callbacks on overlay ContentView**

After `contentView.onResetPosition`:
```swift
contentView.onToggleMode = { [weak self] in
    self?.toggleMode()
}
```

- [ ] **Step 3: Update closePanel()**

Change `closePanel` to use `hideOverlay()` helper:
```swift
@MainActor
private func closePanel() {
    guard !isPinned, isPanelVisible else { return }
    hideOverlay()
}
```

- [ ] **Step 4: Extract showOverlay/hideOverlay from togglePanel**

```swift
@MainActor
private func showOverlay() {
    guard let panel = overlayPanel else { return }
    ensureOnScreen(panel)
    panel.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    isPanelVisible = true
    contentView?.resetAndFocus()
}

@MainActor
private func hideOverlay() {
    guard isPanelVisible else { return }
    isPanelVisible = false
    contentView?.closeAndSave()
    overlayPanel?.orderOut(nil)
    NSApp.hide(nil)
}
```

- [ ] **Step 5: Simplify togglePanel()**

```swift
@MainActor
private func togglePanel() {
    if isPanelVisible { hideOverlay() }
    else { showOverlay() }
}
```

- [ ] **Step 6: Add toggleMode() method**

```swift
@MainActor
private func toggleMode() {
    if isWindowMode {
        // Back to overlay
        normalWindow?.close()
        normalWindow = nil
        isWindowMode = false
        showOverlay()
    } else {
        // Switch to window
        hideOverlay()
        isWindowMode = true
        normalWindow = createNormalWindow()
        normalWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
```

- [ ] **Step 7: Add createNormalWindow()**

Creates `NSWindow` with `[.titled, .closable, .miniaturizable, .resizable]`, default 1/3 screen left, darkAqua appearance. Creates a fresh `ContentView` with all callbacks wired.

```swift
private func createNormalWindow() -> NSWindow {
    var contentView = ContentView()
    contentView.onPinChange = { [weak self] pinned in
        self?.isPinned = pinned
    }
    contentView.onResetPosition = { [weak self] in
        self?.resetPanelPosition()
    }
    contentView.onToggleMode = { [weak self] in
        self?.toggleMode()
    }
    contentView.onEscPressed = { [weak self] in
        self?.toggleMode()
    }

    guard let screen = NSScreen.main?.visibleFrame else {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 600),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable],
                         backing: .buffered, defer: false)
        w.contentView = NSHostingView(rootView: contentView)
        w.appearance = NSAppearance(named: .darkAqua)
        return w
    }

    let width = min(520, screen.width / 3)
    let height: CGFloat = min(600, screen.height - 40)
    let x = screen.minX
    let y = screen.minY + (screen.height - height) / 2

    let win = NSWindow(contentRect: NSRect(x: x, y: y, width: width, height: height),
                       styleMask: [.titled, .closable, .miniaturizable, .resizable],
                       backing: .buffered, defer: false)
    win.title = "askme"
    win.isReleasedWhenClosed = false
    win.delegate = self
    win.contentView = NSHostingView(rootView: contentView)
    win.appearance = NSAppearance(named: .darkAqua)
    return win
}
```

- [ ] **Step 8: Update ⌥Tab handler to dispatch by mode**

```swift
hotKeyManager = HotKeyManager(eventHandler: { [weak self] in
    Task { @MainActor in
        guard let self else { return }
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
})
```

- [ ] **Step 9: Add window delegate — red button → back to overlay**

Extend delegate:
```swift
extension AppDelegate: NSWindowDelegate {
    // Keep existing windowDidResignKey for overlay
    func windowWillClose(_ notification: Notification) {
        guard let win = notification.object as? NSWindow,
              win == normalWindow else { return }
        Task { @MainActor in
            normalWindow = nil
            if isWindowMode {
                isWindowMode = false
                showOverlay()
            }
        }
    }
}
```

- [ ] **Step 10: Update didResignKey observer to not close in window mode**

In `applicationDidFinishLaunching`:
```swift
NotificationCenter.default.addObserver(
    forName: NSWindow.didResignKeyNotification,
    object: panel,
    queue: .main
) { [weak self] _ in
    Task { @MainActor in
        // Only auto-close in overlay mode
        guard !(self?.isWindowMode ?? false) else { return }
        self?.closePanel()
    }
}
```

---

### Task 3: Build and verify

- [ ] **Step 1: Regenerate Xcode project and build**

```bash
xcodegen generate --spec project.yml 2>&1 | tail -1
xcodebuild -project askme.xcodeproj -scheme askme -destination "platform=macOS" CODE_SIGNING_ALLOWED=NO build 2>&1 | grep -E "error:|BUILD|FAIL"
```
Expected: `** BUILD SUCCEEDED **`

- [ ] **Step 2: Commit**

```bash
git add -A && git commit -m "feat: window mode with title bar, resizable, 1/3 screen"
```
