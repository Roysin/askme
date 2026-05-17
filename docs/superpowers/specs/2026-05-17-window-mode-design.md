# askme — Window Mode Design

## Overview

Add a "window mode" toggle to the askme floating overlay, enabling the user to switch to a normal resizable macOS window with title bar.

## Mode Switching

- Top bar button toggles between **Overlay Mode** and **Window Mode**
- ⌥Tab works in both modes (show/hide)
- Switching destroys the previous mode's window and creates a fresh one
- No state persistence across mode switches (position, size not saved)

## Overlay Mode (existing, unchanged)

- `OverlayPanel` (NSPanel, borderless, nonactivatingPanel)
- Fixed 680×500
- No title bar, no red/green/yellow buttons
- Pin-able (Esc/click-outside blocker)
- Edge snapping via `constrainFrameRect`

## Window Mode (new)

- `NormalWindow` (NSWindow, titled, closable, miniaturizable, resizable)
- Default size: 520×600 (narrower/taller, suitable for 1/3 screen)
- Default position: left 1/3 of screen (x = visible.minX, width ≈ visible.width / 3)
- Dark appearance (`.darkAqua`)
- Title bar with traffic light buttons
- Resizable (free resize, Cocoa standard behavior)
- No pin (red button closes the window, which switches back to overlay mode)
- No edge snapping (standard window behavior)
- ContentView is shared — same SwiftUI view used in both modes

## Architecture

```
AskMeApp (@main)
  └─ AppDelegate
       ├─ HotKeyManager (⌥Tab, works in both modes)
       ├─ overlayPanel: OverlayPanel?     // current overlay (nil if never created)
       └─ normalWindow: NormalWindow?     // current window (nil if never created)
```

### Toggle Logic

```
toggleMode()
  ├─ if in overlay mode → hide overlay, create & show NormalWindow
  └─ if in window mode → close NormalWindow, show overlay
```

### Window Delegate

When NormalWindow's red button is clicked: close window → switch back to overlay mode.

## ContentView Changes

- Add `@State var isWindowMode: Bool` (or receive as binding/closure)
- Top bar: add mode toggle button (between Pin and Settings icons)
- Icon: `macwindow.badge.plus` / `rectangle.split.sidebar` or similar SF Symbol

## Data Flow

- When in window mode, SSE streaming and message sending are identical to overlay mode
- Session saving (`closeAndSave`) happens on window close (same as overlay Esc)

## Files

- **MODIFY**: `Sources/App/Entry.swift` — NormalWindow creation, mode toggle logic, hotkey routing
- **MODIFY**: `Sources/Overlay/ContentView.swift` — mode toggle button, isWindowMode UI adaptations

## Future Considerations (not in scope)

- Remember window mode between app launches
- Multiple windows
- Window mode position presets (left 1/3, right 1/3, etc.)
