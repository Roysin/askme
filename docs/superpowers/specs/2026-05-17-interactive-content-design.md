# Interactive Content Rendering

## Overview

After AI responses are rendered, they contain Markdown text. Add an interactive rendering layer that enriches the content with clickable links, checkboxes, quick-action buttons, and code-block copy buttons — all without modifying the AI provider.

## Architecture

```
Message.content (raw Markdown string)
       ↓
ContentParser.parse() → [ContentSegment]
       ├── .markdown(text)           → MarkdownUI
       ├── .link(url)                → Link view (Cmd+click)
       ├── .checkbox(checked, text)  → Toggle + send
       ├── .quickButtons(labels)     → Capsule buttons → send()
       └── .codeBlock(code, lang)    → MarkdownUI + Copy overlay
       ↓
SwiftUI MessageBubble
```

- A function `parseInteractiveContent(_:)` scans the Markdown string and splits it into segments
- Each segment maps to a SwiftUI view
- Checkbox and quick button interactions reuse ContentView's `send()` flow via callback

## Components

### 1. Content Parser

Pure Swift function that takes a Markdown string and returns `[ContentSegment]`:

```swift
enum ContentSegment: Hashable {
    case markdown(String)                 // plain markdown text
    case checkbox(Bool, String)           // checked, label text
    case quickButtons([String])           // button labels
}

func parseInteractiveContent(_ text: String) -> [ContentSegment] {
    // Scan for:
    // 1. Checkbox patterns [x] or [ ] at line start
    // 2. Quick button patterns [label] at end of content (after a divider or last paragraph)
    // 3. Everything else is markdown
}
```

**Heuristic for quick buttons**: scan from the bottom. If the last paragraph(s) contain only `[label]` patterns (no other text), treat them as quick buttons. Everything before that is markdown.

### 2. Clickable Links

MarkdownUI's built-in link handling + `.environment(\.openURL, OpenURLAction)`:
- On Cmd+click: `NSWorkspace.shared.open(url)` in default browser
- On regular click: send the URL as a user message

### 3. Checkbox Rendering

```swift
struct CheckboxView: View {
    let checked: Bool
    let label: String
    let onToggle: (Bool, String) -> Void  // sends updated markdown back

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(checked ? .accent : .tertiary)
                .onTapGesture { onToggle(!checked, label) }
            Text(label)
                .foregroundStyle(.primary)
        }
    }
}
```

### 4. Quick Action Buttons

```swift
struct QuickButtonsView: View {
    let labels: [String]
    let onTap: (String) -> Void  // sends button label as user message

    var body: some View {
        HStack(spacing: 8) {
            ForEach(labels, id: \.self) { label in
                Button(label) { onTap(label) }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Color.accent.opacity(0.15))
                    .foregroundStyle(Color.accent)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Color.accent.opacity(0.3), lineWidth: 1))
            }
        }
    }
}
```

### 5. Code Block Copy Button

```swift
struct CodeBlockView: View {
    let code: String

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Markdown(code)  // rendered by MarkdownUI
            Button(action: copyCode) {
                Image(systemName: "doc.on.doc")
                    .font(.caption)
                    .padding(4)
            }
            .buttonStyle(.plain)
            .help("复制代码")
        }
    }
}
```

## Data Flow (Checkbox & Quick Button)

```
User taps checkbox/button
       ↓
ContentView.sendMessage(text)
       ↓
messages.append(userMessage)
       ↓
AIService.sendMessageStreaming(session:)
       ↓
... normal flow ...
```

- No changes to AIService, SessionStorage, or Models
- Checkbox and button reuse the same `send()` pipeline
- The callback passes through ContentView which already owns the `send()` flow

## Implementation Plan

### Phase 1: Content Parser

Add `ContentSegment` enum and `parseInteractiveContent()` in a new file `Sources/Overlay/ContentParser.swift`. Test with various message strings.

### Phase 2: Interactive Views

Create the SwiftUI views for each segment type in the same file or alongside MessageBubble.

### Phase 3: Wire into MessageBubble

Replace the existing `Markdown(message.content)` with a switch over `ContentSegment` segments.

### Phase 4: Clickable Links + Code Copy

Add `openURL` handler and code block copy button.

## Files

- **NEW**: `Sources/Overlay/ContentParser.swift`
- **MODIFY**: `Sources/Overlay/ContentView.swift` (MessageBubble, add callbacks)

## Out of Scope (for this iteration)

- AI-generated forms (text input, sliders, date pickers)
- Mini charts and diagrams
- Foldable/expandable sections
- Rating/feedback widgets
