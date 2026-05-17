# Interactive Content Rendering — Implementation Plan

> **For agentic workers:** Step-by-step tasks. All code in Swift. No MarkdownUI theme changes needed. Parser + views + wiring in ContentView.

**Goal:** Parse AI responses for checkboxes, quick-action buttons, and clickable links, then render them as interactive SwiftUI views. Add code-block copy button.

**Architecture:** A parser function splits `message.content` into `[ContentSegment]`. MessageBubble switches over segments and renders each as the appropriate view. Tapping a checkbox or quick button sends the updated text back to the AI via `ContentView.sendMessage()`.

---

## File Structure

```
Sources/Overlay/
├── ContentParser.swift     # NEW — Segment enum + parser
└── ContentView.swift       # MODIFY — MessageBubble, interactive views, callbacks
```

---

### Task 1: ContentParser — Segment enum + parser function

**Files:**
- Create: `Sources/Overlay/ContentParser.swift`

- [ ] **Step 1: Create ContentParser.swift**

```swift
import Foundation

enum ContentSegment: Hashable {
    case markdown(String)
    case checkbox(checked: Bool, label: String)
    case quickButtons([String])
}

/// Parse a message content string into interactive segments.
/// - Checkboxes: lines starting with `[x]` or `[ ]` at the beginning of a line
/// - Quick buttons: lines matching only `[label]` pattern, grouped at the end
/// - Everything else: markdown
func parseInteractiveContent(_ text: String) -> [ContentSegment] {
    let lines = text.components(separatedBy: .newlines)
    var segments: [ContentSegment] = []
    var markdownLines: [String] = []
    var potentialButtons: [String] = []
    var foundNonButtonLine = false

    // Process from top to bottom
    for line in lines {
        let trimmed = line.trimmingCharacters(in: .whitespaces)

        // Checkbox pattern: [x] or [ ] at start
        if trimmed.hasPrefix("[x] ") || trimmed.hasPrefix("[X] ") {
            flushMarkdown(&markdownLines, into: &segments)
            let label = String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespaces)
            segments.append(.checkbox(checked: true, label: label))
            potentialButtons.removeAll()
            continue
        }
        if trimmed.hasPrefix("[ ] ") {
            flushMarkdown(&markdownLines, into: &segments)
            let label = String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespaces)
            segments.append(.checkbox(checked: false, label: label))
            potentialButtons.removeAll()
            continue
        }

        // Quick button pattern: [something]
        let isButton = trimmed.hasPrefix("[") && trimmed.hasSuffix("]") && !trimmed.contains(" ")
            && trimmed.count > 2 && trimmed.count < 30
        if isButton {
            potentialButtons.append(trimmed)
            continue
        }

        // Not a special line — flush any pending buttons as markdown
        if !potentialButtons.isEmpty {
            for b in potentialButtons { markdownLines.append(b) }
            potentialButtons.removeAll()
        }
        markdownLines.append(line)
    }

    // Trailing content: if only buttons remain, emit as quickButtons
    if !potentialButtons.isEmpty {
        flushMarkdown(&markdownLines, into: &segments)
        let labels = potentialButtons.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "[]")) }
        segments.append(.quickButtons(labels))
    } else {
        flushMarkdown(&markdownLines, into: &segments)
    }

    return segments
}

private func flushMarkdown(_ lines: inout [String], into segments: inout [ContentSegment]) {
    guard !lines.isEmpty else { return }
    let md = lines.joined(separator: "\n")
    segments.append(.markdown(md))
    lines.removeAll()
}
```

---

### Task 2: Interactive Views — checkbox, quick buttons, copy button, openURL

**Files:**
- Modify: `Sources/Overlay/ContentView.swift`

- [ ] **Step 1: Add Checkbox view**

Add before `MessageBubble`:
```swift
// MARK: - Checkbox

struct CheckboxRow: View {
    let checked: Bool
    let label: String
    let onTap: (String) -> Void  // sends updated markdown text

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 13))
                .foregroundStyle(checked ? Color.accent : .tertiary)
                .onTapGesture {
                    let prefix = checked ? "[ ]" : "[x]"
                    onTap("\(prefix) \(label)")
                }
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}
```

- [ ] **Step 2: Add QuickButtonRow view**

Add after CheckboxRow:
```swift
// MARK: - Quick Buttons

struct QuickButtonRow: View {
    let labels: [String]
    let onTap: (String) -> Void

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
        .padding(.top, 4)
    }
}
```

- [ ] **Step 3: Add openURL environment to ContentView body**

In `var body: some View`, add after `.environment(\.colorScheme, .dark)`:
```swift
.environment(\.openURL, OpenURLAction { url in
    NSWorkspace.shared.open(url)
    return .handled
})
```

- [ ] **Step 4: Add code block copy overlay**

The MarkdownUI `.basic` theme renders code blocks. To add a copy button overlay, I need to customize the code block rendering. However, MarkdownUI's theme API can be complex (as we discovered earlier).

Simpler approach: wrap the Markdown view with a transparent overlay that uses Introspection to find code blocks, OR just add a copy button rendered manually.

Since MarkdownUI theme customization is unreliable, let me skip the code block copy button for now and note it as a future enhancement. The remaining three features (links, checkbox, quick buttons) already provide substantial interactivity.

---

### Task 3: Wire parser into MessageBubble

**Files:**
- Modify: `Sources/Overlay/ContentView.swift`

- [ ] **Step 1: Add onSendMessage callback to MessageBubble**

MessageBubble needs a way to send messages back when user taps a checkbox or button. Add a `onSendMessage: ((String) -> Void)?` to ContentView and pass it down.

In ContentView, add a `sendMessage(_:)` method and a callback:
```swift
/// Called when an interactive element (checkbox, quick button) sends a message
var onInteractiveAction: ((String) -> Void)?
```

- [ ] **Step 2: Add `onInteractiveAction` to ContentView**

Add the state/closure:
```swift
var onInteractiveAction: ((String) -> Void)?
```

Add the handler method:
```swift
private func handleInteractiveAction(_ text: String) {
    // Directly send the text as a user message
    messages.append(Message(role: .user, content: text))
    input = ""
    messages.append(Message(role: .assistant, content: "", isLoading: true))
    isLoading = true

    let service: AIService
    if provider == .hermes {
        let h = HermesService(config: config, resumeSessionID: hermesSessionID)
        service = h
    } else {
        service = OpenClawService(config: config)
    }

    Task { [self, service] in
        do {
            var content = ""
            for try await chunk in service.sendMessageStreaming(session: currentSession) {
                content += chunk
                if let idx = messages.lastIndex(where: { $0.isLoading }) {
                    messages[idx].content = content
                }
            }
            finalizeMessage(content: content)
            if let hermes = service as? HermesService, let sid = hermes.lastSessionID {
                hermesSessionID = sid
            }
        } catch {
            let errMsg = "**错误**: \(error.localizedDescription)"
            if let idx = messages.lastIndex(where: { $0.isLoading }) {
                messages[idx].content = errMsg
                messages[idx].isLoading = false
            }
            isLoading = false
        }
    }
}
```

- [ ] **Step 3: Update MessageBubble to use ContentParser**

Replace the `Markdown(message.content)` block with segmented rendering:

```swift
if message.isLoading && message.content.isEmpty {
    TypingIndicator()
        .frame(height: 20)
} else {
    let segments = parseInteractiveContent(message.content)
    ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
        switch segment {
        case .markdown(let md):
            Markdown(md)
                .markdownTheme(darkTheme)
                .textSelection(.enabled)
                .background(Color.clear)
        case .checkbox(let checked, let label):
            CheckboxRow(checked: checked, label: label) { text in
                // Send the updated checkbox text
            }
        case .quickButtons(let labels):
            QuickButtonRow(labels: labels) { label in
                // Send the label as a message
            }
        }
    }
}
```

But wait — the checkbox and button callbacks need to trigger a message send. In the current architecture, MessageBubble doesn't have access to the ContentView's send function. I need to pass a callback down.

- [ ] **Step 4: Pass callbacks to MessageBubble**

In the ForEach in messageList:
```swift
MessageBubble(message: msg, provider: provider, onAction: handleInteractiveAction)
```

Update MessageBubble:
```swift
struct MessageBubble: View {
    let message: Message
    let provider: Provider
    let onAction: ((String) -> Void)?

    var body: some View {
        ...
        if message.isLoading && message.content.isEmpty {
            TypingIndicator()
        } else {
            let segments = parseInteractiveContent(message.content)
            ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                switch segment {
                case .markdown(let md):
                    Markdown(md)
                        .markdownTheme(darkTheme)
                        .textSelection(.enabled)
                        .background(Color.clear)
                case .checkbox(let checked, let label):
                    CheckboxRow(checked: checked, label: label) { text in
                        onAction?(text)
                    }
                case .quickButtons(let labels):
                    QuickButtonRow(labels: labels) { label in
                        onAction?(label)
                    }
                }
            }
        }
        ...
    }
}
```

- [ ] **Step 5: Connect MessageList ForEach**

In messageList, update the ForEach to pass the callback:
```swift
MessageBubble(message: msg, provider: provider, onAction: handleInteractiveAction)
```

And add `handleInteractiveAction` as a method on ContentView (same as Step 2).

---

### Task 4: Regenerate project, build, and commit

- [ ] **Step 1: Build**

```bash
xcodegen generate --spec project.yml 2>&1 | tail -1
xcodebuild -project askme.xcodeproj -scheme askme -destination "platform=macOS" CODE_SIGNING_ALLOWED=NO build 2>&1 | grep -E "error:|BUILD|FAIL"
```
Expected: `** BUILD SUCCEEDED **`

- [ ] **Step 2: Commit**

```bash
git add -A && git commit -m "feat: interactive content — checkboxes, quick buttons, clickable links"
```
