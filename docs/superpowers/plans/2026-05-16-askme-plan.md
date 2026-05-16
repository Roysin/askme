# askme Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Build a macOS floating overlay app that accepts ⌥Tab global hotkey, lets users type questions, and streams Markdown responses from OpenClaw/Hermes local backends.

**Architecture:** Carbon hotkey → NSPanel overlay hosting SwiftUI → AIService calls local HTTP SSE endpoints → MarkdownUI renders streaming responses. No dock icon, no menu bar. Sessions saved to `~/.askme/sessions/*.md`.

**Tech Stack:** macOS 14.0+, Swift 6, SwiftUI + AppKit, XcodeGen, Carbon HotKey API, MarkdownUI (SPM)

---

## File Structure

```
askme/
├── project.yml                        # XcodeGen project definition
├── Sources/
│   ├── App/
│   │   └── Entry.swift                # @main AskMeApp + AppDelegate
│   ├── HotKey/
│   │   └── HotKeyManager.swift        # Carbon RegisterEventHotKey
│   ├── Overlay/
│   │   ├── OverlayPanel.swift          # NSPanel (borderless, floating)
│   │   └── ContentView.swift           # Main SwiftUI: picker + input + messages
│   ├── Models/
│   │   └── Models.swift               # Provider, Message, Session, AIConfig
│   └── Services/
│       ├── AIService.swift             # Protocol + OpenClaw/Hermes + SSE parser
│       └── SessionStorage.swift        # Config load/save + session MD export
├── Resources/
│   └── Assets.xcassets/
│       └── Contents.json
└── askme/
    └── Info.plist                     # LSUIElement = YES (no dock icon)
```

---

### Task 1: Project Scaffolding

**Files:**
- Create: `askme/project.yml`
- Create: `askme/askme/Info.plist`
- Create: `askme/Resources/Assets.xcassets/Contents.json`

- [ ] **Step 1: Create project.yml**

```yaml
name: askme
options:
  bundleIdPrefix: com.baolisongshu
  deploymentTarget:
    macOS: "14.0"
  xcodeVersion: "16.0"

packages:
  MarkdownUI:
    url: https://github.com/gonzalezreal/swift-markdown-ui
    from: 2.4.0

settings:
  base:
    SWIFT_VERSION: "6.0"
    MARKETING_VERSION: "1.0.0"
    CURRENT_PROJECT_VERSION: "1"
    CODE_SIGN_STYLE: Automatic
    DEVELOPMENT_TEAM: LGAXLSD6PS

targets:
  askme:
    type: application
    platform: macOS
    sources:
      - path: Sources
      - path: Resources
    settings:
      base:
        PRODUCT_NAME: askme
        INFOPLIST_FILE: askme/Info.plist
    dependencies:
      - package: MarkdownUI
        product: MarkdownUI
```

- [ ] **Step 2: Create Info.plist**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
```

- [ ] **Step 3: Create Assets.xcassets/Contents.json**

```json
{
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
```

- [ ] **Step 4: Generate Xcode project**

Run: `cd /Users/baolisongshu/Developer/askme && xcodegen generate --spec project.yml`
Expected: `askme.xcodeproj` created in the askme directory.

---

### Task 2: Data Models

**Files:**
- Create: `askme/Sources/Models/Models.swift`

- [ ] **Step 1: Create Models.swift**

```swift
import Foundation

// MARK: - Provider

enum Provider: String, Codable, CaseIterable, Identifiable {
    case openclaw
    case hermes

    var id: String { rawValue }
    
    var displayName: String {
        switch self {
        case .openclaw: return "OpenClaw"
        case .hermes: return "Hermes"
        }
    }
}

// MARK: - Message

struct Message: Identifiable, Codable {
    let id: UUID
    let role: Role
    var content: String
    let timestamp: Date
    var isLoading: Bool

    enum Role: String, Codable {
        case user
        case assistant
    }

    init(id: UUID = UUID(), role: Role, content: String, timestamp: Date = Date(), isLoading: Bool = false) {
        self.id = id
        self.role = role
        self.content = content
        self.timestamp = timestamp
        self.isLoading = isLoading
    }
}

// MARK: - Session

struct Session: Identifiable, Codable {
    let id: UUID
    var provider: Provider
    var messages: [Message]
    let createdAt: Date
    var hermesSessionID: String?

    var lastUserMessage: String? {
        messages.last(where: { $0.role == .user })?.content
    }

    var title: String {
        guard let first = messages.first(where: { $0.role == .user })?.content else {
            return "新会话"
        }
        let trimmed = first.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count > 30 ? String(trimmed.prefix(30)) + "…" : trimmed
    }

    init(id: UUID = UUID(), provider: Provider, messages: [Message] = [], createdAt: Date = Date(), hermesSessionID: String? = nil) {
        self.id = id
        self.provider = provider
        self.messages = messages
        self.createdAt = createdAt
        self.hermesSessionID = hermesSessionID
    }
}

// MARK: - API Config

struct AIConfig: Codable {
    var openclawBaseURL: String
    var hermesBaseURL: String
    var authToken: String
    var openclawModel: String
    var hermesModel: String

    static let `default` = AIConfig(
        openclawBaseURL: "http://127.0.0.1:18642/v1",
        hermesBaseURL: "http://127.0.0.1:18642/hermes/v1",
        authToken: "",
        openclawModel: "openclaw",
        hermesModel: "hermes-agent"
    )
}
```

---

### Task 3: HotKey Manager

**Files:**
- Create: `askme/Sources/HotKey/HotKeyManager.swift`

- [ ] **Step 1: Create HotKeyManager.swift**

```swift
import Carbon
import Cocoa

final class HotKeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private let eventHandler: () -> Void

    // ⌥Tab: optionKey (0x000800) + kVK_Tab (0x30)
    private let keyCode: UInt32 = 0x30
    private let modifiers: UInt32 = UInt32(optionKey)

    init(eventHandler: @escaping () -> Void) {
        self.eventHandler = eventHandler
        installEventHandler()
    }

    deinit {
        unregister()
    }

    func register() -> Bool {
        guard hotKeyRef == nil else { return true }

        var hotKeyID = EventHotKeyID(signature: 0x414D4B45, id: 1) // "AMKE"
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetEventDispatcherTarget(),
            0,
            &hotKeyRef
        )
        return status == noErr
    }

    func unregister() {
        guard let ref = hotKeyRef else { return }
        UnregisterEventHotKey(ref)
        hotKeyRef = nil
    }

    private func installEventHandler() {
        // Create event handler for hot key events
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                       eventKind: UInt32(kEventHotKeyPressed))
        // Install handler
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetEventDispatcherTarget(),
            { (_, inEvent, userData) -> OSStatus in
                guard let userData = userData else return eventNotHandledErr
                let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                manager.eventHandler()
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            nil
        )
    }
}
```

---

### Task 4: AI Service (Protocol + SSE + OpenClaw + Hermes)

**Files:**
- Create: `askme/Sources/Services/AIService.swift`

- [ ] **Step 1: Create AIService.swift**

```swift
import Foundation

// MARK: - Protocol

protocol AIService {
    func sendMessageStreaming(session: Session) -> AsyncThrowingStream<String, Error>
}

// MARK: - SSE Parser

enum SSEError: Error, LocalizedError {
    case invalidURL
    case httpError(Int)
    case noData
    case cancelled

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "无效的 API 地址"
        case .httpError(let code): return "服务器错误 (HTTP \(code))"
        case .noData: return "未收到数据"
        case .cancelled: return "请求已取消"
        }
    }
}

private func parseSSE(_ data: Data, yield: (String) -> Void) -> Bool {
    guard let event = String(data: data, encoding: .utf8) else { return false }
    var isDone = false
    for line in event.split(separator: "\n") {
        let s = String(line)
        guard s.hasPrefix("data: ") else { continue }
        let payload = String(s.dropFirst(6)).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" { isDone = true; continue }
        guard let json = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let delta = choices.first?["delta"] as? [String: Any],
              let content = delta["content"] as? String else { continue }
        yield(content)
    }
    return isDone
}

private func makeStreamingRequest(url: URL, body: [String: Any], token: String) -> AsyncThrowingStream<String, Error> {
    AsyncThrowingStream { continuation in
        let task = Task {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !token.isEmpty {
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.timeoutInterval = 180

            do {
                let (asyncBytes, response) = try await URLSession.shared.bytes(for: request)
                guard let httpResponse = response as? HTTPURLResponse else {
                    continuation.finish(throwing: SSEError.noData)
                    return
                }
                guard httpResponse.statusCode == 200 else {
                    continuation.finish(throwing: SSEError.httpError(httpResponse.statusCode))
                    return
                }

                var buffer = Data()
                for try await byte in asyncBytes {
                    if Task.isCancelled { continuation.finish(throwing: SSEError.cancelled); return }
                    buffer.append(byte)
                    if buffer.count >= 2 && buffer[buffer.count - 2] == 0x0A && buffer[buffer.count - 1] == 0x0A {
                        let done = parseSSE(buffer.dropLast(2)) { continuation.yield($0) }
                        buffer = Data()
                        if done { break }
                    }
                }
                continuation.finish()
            } catch is CancellationError {
                continuation.finish(throwing: SSEError.cancelled)
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
    }
}

// MARK: - OpenClaw Service

final class OpenClawService: AIService {
    private let config: AIConfig

    init(config: AIConfig) {
        self.config = config
    }

    func sendMessageStreaming(session: Session) -> AsyncThrowingStream<String, Error> {
        guard let url = URL(string: "\(config.openclawBaseURL)/chat/completions") else {
            return AsyncThrowingStream { $0.finish(throwing: SSEError.invalidURL) }
        }

        let messages = session.messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        let body: [String: Any] = [
            "model": config.openclawModel,
            "messages": messages,
            "stream": true
        ]

        return makeStreamingRequest(url: url, body: body, token: config.authToken)
    }
}

// MARK: - Hermes Service

final class HermesService: AIService {
    private let config: AIConfig
    private var sessionID: String? {
        didSet {
            // Store session ID so caller can persist it
            if let sid = sessionID { _lastSessionID = sid }
        }
    }
    private var _lastSessionID: String?

    var lastSessionID: String? { _lastSessionID }

    init(config: AIConfig) {
        self.config = config
    }

    func sendMessageStreaming(session: Session) -> AsyncThrowingStream<String, Error> {
        guard let url = URL(string: "\(config.hermesBaseURL)/chat/completions") else {
            return AsyncThrowingStream { $0.finish(throwing: SSEError.invalidURL) }
        }

        let messages = session.messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        var body: [String: Any] = [
            "messages": messages,
        ]
        if let sid = session.hermesSessionID ?? _lastSessionID {
            body["session_id"] = sid
        }

        return AsyncThrowingStream { continuation in
            let task = Task {
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                if !self.config.authToken.isEmpty {
                    request.setValue("Bearer \(self.config.authToken)", forHTTPHeaderField: "Authorization")
                }
                request.httpBody = try JSONSerialization.data(withJSONObject: body)
                request.timeoutInterval = 180

                do {
                    let (data, response) = try await URLSession.shared.data(for: request)
                    guard let httpResponse = response as? HTTPURLResponse else {
                        continuation.finish(throwing: SSEError.noData)
                        return
                    }
                    guard httpResponse.statusCode == 200 else {
                        continuation.finish(throwing: SSEError.httpError(httpResponse.statusCode))
                        return
                    }
                    // Try to extract session_id from response
                    if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let sid = json["session_id"] as? String {
                        self._lastSessionID = sid
                    }
                    // Parse content
                    if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let choices = json["choices"] as? [[String: Any]],
                       let message = choices.first?["message"] as? [String: Any],
                       let content = message["content"] as? String {
                        // Yield full content at once (Hermes test uses non-streaming)
                        continuation.yield(content)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
```

---

### Task 5: Session Storage

**Files:**
- Create: `askme/Sources/Services/SessionStorage.swift`

- [ ] **Step 1: Create SessionStorage.swift**

```swift
import Foundation

final class SessionStorage {
    private let fileManager = FileManager.default
    private let configDir: URL
    private let sessionsDir: URL
    private let configPath: URL

    init() {
        let home = fileManager.homeDirectoryForCurrentUser
        configDir = home.appendingPathComponent(".askme")
        sessionsDir = configDir.appendingPathComponent("sessions")
        configPath = configDir.appendingPathComponent("config.json")

        try? fileManager.createDirectory(at: sessionsDir, withIntermediateDirectories: true)
    }

    // MARK: - Config

    func loadConfig() -> AIConfig {
        guard let data = try? Data(contentsOf: configPath),
              let config = try? JSONDecoder().decode(AIConfig.self, from: data)
        else {
            return .default
        }
        return config
    }

    func saveConfig(_ config: AIConfig) {
        guard let data = try? JSONEncoder().encode(config) else { return }
        try? data.write(to: configPath)
    }

    // MARK: - Session Export

    func saveSessionToMD(_ session: Session) {
        let dateStr = ISO8601DateFormatter().string(from: session.createdAt)
            .replacingOccurrences(of: ":", with: "-")
            .components(separatedBy: "+").first ?? "unknown"
        let title = session.title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let filename = "\(dateStr)-\(title).md"
        let path = sessionsDir.appendingPathComponent(filename)

        var md = "# \(session.title)\n\n"
        md += "**时间**: \(session.createdAt.formatted())\n"
        md += "**Provider**: \(session.provider.displayName)\n"
        if let sid = session.hermesSessionID {
            md += "**Session ID**: \(sid)\n"
        }
        md += "\n---\n\n"

        for message in session.messages {
            let role = message.role == .user ? "### 👤 You" : "### 🤖 Assistant"
            md += "\(role) (\(message.timestamp.formatted(date: .omitted, time: .shortened)))\n\n"
            md += "\(message.content)\n\n"
        }

        try? md.write(to: path, atomically: true, encoding: .utf8)
    }
}
```

---

### Task 6: Overlay Panel

**Files:**
- Create: `askme/Sources/Overlay/OverlayPanel.swift`

- [ ] **Step 1: Create OverlayPanel.swift**

```swift
import AppKit
import SwiftUI

final class OverlayPanel: NSPanel {
    convenience init(contentView: some View) {
        let rect = Self.centeredRect(width: 680, height: 500)

        self.init(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isOpaque = false
        self.backgroundColor = NSColor.clear
        self.hasShadow = true
        self.isMovableByBackground = false
        self.hidesOnDeactivate = false

        // Visual effect background
        let visualEffect = NSVisualEffectView()
        visualEffect.material = .sidebar
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 14
        visualEffect.layer?.masksToBounds = true
        visualEffect.cornerRadius = 14

        // Hosting controller
        let hostingController = NSHostingController(rootView: contentView)
        hostingController.view.wantsLayer = true
        hostingController.view.layer?.cornerRadius = 14
        hostingController.view.layer?.masksToBounds = true

        visualEffect.addSubview(hostingController.view)
        hostingController.view.frame = visualEffect.bounds
        hostingController.view.autoresizingMask = [.width, .height]

        self.contentView = visualEffect
        self.contentViewController = hostingController
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    static func centeredRect(width: CGFloat, height: CGFloat) -> NSRect {
        guard let screen = NSScreen.main?.visibleFrame else {
            return NSRect(x: 0, y: 0, width: width, height: height)
        }
        let x = screen.midX - width / 2
        let y = screen.midY - height / 2 + 80 // slightly above center
        return NSRect(x: x, y: y, width: width, height: height)
    }

    func recenter() {
        setFrame(Self.centeredRect(width: frame.width, height: frame.height), display: true)
    }
}
```

---

### Task 7: Content View (Main SwiftUI)

**Files:**
- Create: `askme/Sources/Overlay/ContentView.swift`

- [ ] **Step 1: Create ContentView.swift**

```swift
import SwiftUI
import MarkdownUI

struct ContentView: View {
    @State private var provider: Provider = .openclaw
    @State private var input: String = ""
    @State private var messages: [Message] = []
    @State private var isLoading = false
    @State private var sessionID: String?
    @State private var config: AIConfig
    @State private var showConfig = false

    private let storage = SessionStorage()

    private var currentSession: Session {
        Session(provider: provider, messages: messages, hermesSessionID: sessionID)
    }

    private var aiService: AIService {
        switch provider {
        case .openclaw:
            return OpenClawService(config: config)
        case .hermes:
            return HermesService(config: config)
        }
    }

    init() {
        let cfg = SessionStorage().loadConfig()
        _config = State(initialValue: cfg)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top bar
            topBar

            Divider()

            // Messages
            messageList

            // Input area
            inputBar
        }
        .background(
            VisualEffectBackground(material: .sidebar, blendingMode: .behindWindow)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
        )
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 8) {
            // Provider picker
            Picker("", selection: $provider) {
                ForEach(Provider.allCases) { p in
                    Text(p.displayName).tag(p)
                }
            }
            .pickerStyle(.menu)
            .frame(width: 120)

            Spacer()

            // Config button
            Button(action: { showConfig.toggle() }) {
                Image(systemName: "gearshape")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showConfig) {
                configView
            }

            // New session
            Button("新建") { resetSession() }
                .buttonStyle(.plain)
                .font(.callout)
                .disabled(messages.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Config Popover

    private var configView: some View {
        Form {
            TextField("OpenClaw URL", text: $config.openclawBaseURL)
            TextField("Hermes URL", text: $config.hermesBaseURL)
            SecureField("Token", text: $config.authToken)
            TextField("OpenClaw 模型", text: $config.openclawModel)
            TextField("Hermes 模型", text: $config.hermesModel)
            Button("保存") {
                storage.saveConfig(config)
                showConfig = false
            }
        }
        .padding()
        .frame(width: 320)
    }

    // MARK: - Message List

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if messages.isEmpty {
                        emptyState
                    } else {
                        ForEach(messages) { message in
                            MessageBubble(message: message)
                                .id(message.id)
                        }
                    }
                }
                .padding(16)
            }
            .onChange(of: messages.count) { _ in
                if let last = messages.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "text.bubble")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("输入问题开始对话")
                .foregroundStyle(.secondary)
            Text("Enter 发送 · Esc 关闭")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Input Bar

    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField("输入问题...", text: $input)
                .textFieldStyle(.plain)
                .font(.body)
                .disabled(isLoading)
                .onSubmit { send() }

            if isLoading {
                ProgressView()
                    .scaleEffect(0.7)
                    .frame(width: 20)
            } else {
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                }
                .buttonStyle(.plain)
                .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
                .keyboardShortcut(.return, modifiers: [])
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Actions

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isLoading else { return }

        let userMessage = Message(role: .user, content: text)
        messages.append(userMessage)
        input = ""

        let assistantMessage = Message(role: .assistant, content: "", isLoading: true)
        messages.append(assistantMessage)
        isLoading = true

        Task {
            do {
                var content = ""
                let stream = aiService.sendMessageStreaming(session: currentSession)
                for try await chunk in stream {
                    content += chunk
                    if let idx = messages.lastIndex(where: { $0.isLoading }) {
                        messages[idx].content = content
                    }
                }
                if let idx = messages.lastIndex(where: { $0.isLoading }) {
                    messages[idx].content = content
                    messages[idx].isLoading = false
                }
                isLoading = false
                // Extract Hermes session ID
                if provider == .hermes {
                    // Session ID is tracked within the service instance
                }
            } catch {
                if let idx = messages.lastIndex(where: { $0.isLoading }) {
                    messages[idx].content = "**错误**: \(error.localizedDescription)"
                    messages[idx].isLoading = false
                }
                isLoading = false
            }
        }
    }

    private func resetSession() {
        // Save current session
        guard !messages.isEmpty else { return }
        let session = currentSession
        storage.saveSessionToMD(session)

        // Reset
        messages = []
        sessionID = nil
        provider = .openclaw
    }
}

// MARK: - Message Bubble

struct MessageBubble: View {
    let message: Message

    var body: some View {
        HStack {
            if message.role == .user {
                Spacer(minLength: 40)
            }
            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 4) {
                // Role label
                Text(message.role == .user ? "你" : providerName)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                // Content
                if message.isLoading && message.content.isEmpty {
                    ProgressView()
                        .scaleEffect(0.8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Markdown(message.content)
                        .markdownTheme(.docC)
                        .markdownCodeSyntaxHighlighter(.splash(theme: .pojoacademy(withFont: .init(size: 13))))
                        .textSelection(.enabled)
                }
            }
            .padding(12)
            .background(message.role == .user ? Color.accentColor.opacity(0.12) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            if message.role == .assistant {
                Spacer(minLength: 40)
            }
        }
    }

    private var providerName: String {
        "Assistant"
    }
}

// MARK: - Visual Effect Background

struct VisualEffectBackground: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}
```

Wait, the MarkdownUI theme and code syntax highlighter might not work like that. Let me simplify - I need to check the actual MarkdownUI API.

The MarkdownUI library from gonzalezreal has:
- `Markdown { content }` view
- `.markdownTheme(...)` modifier
- `.markdownCodeSyntaxHighlighter(...)` modifier

The theme `.docC` might not exist. Let me use a simpler theme. Actually, the default theme should work fine.

For code syntax highlighting, the library supports `.splash(theme:)` but that requires importing Splash. Let me just not use code highlighting for now and keep it simple.

Let me revise the MessageBubble to be simpler:

```swift
Markdown(message.content)
    .markdownTheme(.basic)
```

Actually, I should check what themes MarkdownUI offers. The library includes:
- `.basic` - Simple theme
- `.gitHub` - GitHub-style
- `.docC` - Apple DocC-style

Let me use `.gitHub` which is more familiar.

And for the code syntax highlighting, we can skip it for now. The basic Markdown rendering will still show code blocks correctly (monospace, indented).

Let me revise the ContentView.

Also, I realized I need to handle the Hermes session ID properly. The HermesService currently stores it internally but doesn't expose it back to the ContentView. Let me rethink this.

Actually, for the initial version, let me simplify:
- OpenClaw uses streaming (SSE) 
- Hermes uses non-streaming (since the test shows non-streaming, and I don't know if Hermes supports streaming via the gateway)

Wait, looking at test_gateway.py again, it uses model "hermes-agent" with `/v1/chat/completions` which supports streaming (SSE). But test_hermes.py uses `/hermes/v1/chat/completions` which is the Hermes-specific endpoint and uses non-streaming.

Let me support both:
- OpenClaw: streaming via SSE at `/v1/chat/completions`
- Hermes: can support both, but let me keep non-streaming for simplicity with session_id handling

Actually, for the session_id issue - let me think about this more carefully. The HermesService creates a stream, and during that stream we get the session_id from the response. We need to pipe that back to the ContentView so it can be stored.

One clean approach: Have the `sendMessageStreaming` return session_id alongside content. But AsyncThrowingStream only yields one type.

Alternative: Have a callback or a property on the service that gets updated. But the service is recreated each time in the current design.

Simplest approach: The HermesService returns the session_id as part of the content stream (first yield is the session_id as a JSON, then content). But that's ugly.

Better approach: Have the service update a session state when messages are sent. Let me adjust the design:

```swift
protocol AIService {
    func sendMessageStreaming(session: Session) -> AsyncThrowingStream<String, Error>
}

class OpenClawService: AIService {
    // nothing special
}

class HermesService: AIService {
    private var currentSessionID: String?
    var lastSessionID: String? { currentSessionID }
    
    func sendMessageStreaming(session: Session) -> AsyncThrowingStream<String, Error> {
        // ...
        // After response, parse session_id and store it
        // ...
    }
}
```

Then in ContentView:
```swift
private var aiService: AIService {
    let service: AIService
    switch provider {
    case .openclaw:
        service = OpenClawService(config: config)
    case .hermes:
        service = HermesService(config: config)
    }
    return service
}
```

But this creates a new service each time `aiService` is accessed. The session_id would be lost.

Let me store the service instances in @State instead:

```swift
@State private var openclawService: OpenClawService?
@State private var hermesService: HermesService?
```

Or even simpler: just create services as needed and handle session_id via a callback or delegate pattern. 

Actually, the SIMPLEST approach: switch to passing the session's hermesSessionID to the service, and have the service return the updated session_id. But that's awkward with a stream.

Let me just store the service as @State and have the HermesService hold state. Here's the cleanest approach:

```swift
@State private var currentHermesService: HermesService?

private func send() {
    // ...
    let service: AIService
    if provider == .hermes {
        let h = HermesService(config: config)
        currentHermesService = h
        service = h
    } else {
        service = OpenClawService(config: config)
    }
    
    Task {
        // ... streaming ...
        if provider == .hermes {
            sessionID = currentHermesService?.lastSessionID
        }
    }
}
```

This works. Let me revise the ContentView code.

OK, I think the ContentView is getting complex. Let me write a cleaner version. Let me consolidate my thoughts and write the final plan.

Actually, for the plan, let me keep the ContentView more straightforward and less bug-prone. Let me handle the service creation differently.

Actually, let me just write the entire ContentView.swift in the plan with all the fixes.

One more thing - the `onChange(of:)` API changed in Swift 6/macOS 14. It uses the modern `onChange` signature:
```swift
.onChange(of: messages.count) { oldCount, newCount in ... }
```

Wait, the two-parameter `onChange(of:initial:_:)` was introduced in Swift 5.9/iOS 17/macOS 14. But the single-parameter version is deprecated. Since we target macOS 14, I should use the two-parameter version.

Actually, `.onChange(of:)` with two closures (old, new) is available starting from Swift 5.9. In macOS 14.0+, we can use it. But the old single-parameter form is deprecated but still works. For Swift 6, the old form might generate warnings. Let me use the new form:

```swift
.onChange(of: messages.count) { _, _ in
    if let last = messages.last {
        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
    }
}
```

Actually, I just realized that I need to double check: the `onChange(of:initial:_:)` with the two-action closure was introduced in Swift 5.9 / iOS 17 / macOS 14. The signature is:
```swift
func onChange<V>(of value: V, initial: Bool = false, _ action: @escaping (V, V) -> Void) -> some View where V : Equatable
```
The old `onChange(of:perform:)` with a single closure is deprecated in iOS 17+.

So I should use:
```swift
.onChange(of: messages.count) { _, _ in
    if let last = messages.last {
        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
    }
}
```

OK let me write the final ContentView now.

Also, I want to make sure Cmd+Q works to quit the app when the panel is focused. Since the panel is .nonactivatingPanel, it won't capture keyboard events by default. I need to add a keyboard handler.

I can add this in the ContentView:
```swift
.onExitCommand { NSApp.terminate(nil) }
```

Or handle it via the panel's key down. Actually, `.onExitCommand` handles Esc (cancel), not Cmd+Q. For Cmd+Q, I can use:
```swift
.background(Button("") { NSApp.terminate(nil) }.keyboardShortcut("q", modifiers: .command).hidden())
```

This is a SwiftUI trick: place a hidden button with the keyboard shortcut.

For Esc, I can use:
```swift
.onExitCommand {
    // close panel
}
```

OK, but actually, since the panel is non-activating and borderless, I need to make sure keyboard events reach it. The `canBecomeKey = true` should help. And for the escape key, I can use the SwiftUI `onExitCommand` modifier.

Let me include all of this in the ContentView.

Also, I should handle the case where the overlay needs to be toggled (show/hide) and reset focus. Let me add a way to tell the ContentView to focus the text field.

In SwiftUI, I can use `@FocusState`:
```swift
@FocusState private var isInputFocused: Bool

TextField("输入问题...", text: $input)
    .focused($isInputFocused)
```

And when the panel becomes key, I need to set `isInputFocused = true`. This can be done via the AppDelegate or by responding to the panel becoming key.

Actually, the simplest way: use `NSApplicationDelegate.applicationDidBecomeActive` or observe the panel's `becomeKey` notification.

Let me handle this in the AppDelegate by posting a notification when the panel shows.

OK, let me now write the complete, final plan with all the code. Let me be thorough.

Let me also double-check: for the `onChange` API in Swift 6 with macOS 14, I should use the new closure signature. Let me check:

```swift
func onChange<V>(of value: V, initial: Bool = false, _ action: @escaping (_ oldValue: V, _ newValue: V) -> Void) -> some View where V : Equatable
```

Yes, two parameters, first is old, second is new. Or I can just use `(_, _) in` since I don't need the values.

Let me write the complete plan now. I'll be very precise with the code.<｜end▁of▁thinking｜>

<｜｜DSML｜｜tool_calls>
<｜｜DSML｜｜invoke name="Write">
<｜｜DSML｜｜parameter name="content" string="true"># askme Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Build a macOS floating overlay app that accepts ⌥Tab global hotkey, lets users type questions, and streams Markdown responses from OpenClaw/Hermes local backends.

**Architecture:** Carbon hotkey → NSPanel overlay hosting SwiftUI → AIService calls local HTTP SSE endpoints → MarkdownUI renders streaming responses. No dock icon, no menu bar. Sessions saved to `~/.askme/sessions/*.md`.

**Tech Stack:** macOS 14.0+, Swift 6, SwiftUI + AppKit, XcodeGen, Carbon HotKey API, MarkdownUI (SPM)

---

## File Structure

```
askme/
├── project.yml                        # XcodeGen project definition
├── Sources/
│   ├── App/
│   │   └── Entry.swift                # @main AskMeApp + AppDelegate
│   ├── HotKey/
│   │   └── HotKeyManager.swift        # Carbon RegisterEventHotKey
│   ├── Overlay/
│   │   ├── OverlayPanel.swift          # NSPanel (borderless, floating)
│   │   └── ContentView.swift           # Main SwiftUI: picker + input + messages
│   ├── Models/
│   │   └── Models.swift                # Provider, Message, Session, AIConfig
│   └── Services/
│       ├── AIService.swift             # Protocol + OpenClaw/Hermes + SSE parser
│       └── SessionStorage.swift        # Config load/save + session MD export
├── Resources/
│   └── Assets.xcassets/
│       └── Contents.json
└── askme/
    └── Info.plist                     # LSUIElement = YES (no dock icon)
```

---

### Task 1: Project Scaffolding

**Files:**
- Create: `askme/project.yml`
- Create: `askme/askme/Info.plist`
- Create: `askme/Resources/Assets.xcassets/Contents.json`

- [ ] **Step 1: Create project.yml**

```yaml
name: askme
options:
  bundleIdPrefix: com.baolisongshu
  deploymentTarget:
    macOS: "14.0"
  xcodeVersion: "16.0"

packages:
  MarkdownUI:
    url: https://github.com/gonzalezreal/swift-markdown-ui
    from: 2.4.0

settings:
  base:
    SWIFT_VERSION: "6.0"
    MARKETING_VERSION: "1.0.0"
    CURRENT_PROJECT_VERSION: "1"
    CODE_SIGN_STYLE: Automatic
    DEVELOPMENT_TEAM: LGAXLSD6PS

targets:
  askme:
    type: application
    platform: macOS
    sources:
      - path: Sources
      - path: Resources
    settings:
      base:
        PRODUCT_NAME: askme
        INFOPLIST_FILE: askme/Info.plist
    dependencies:
      - package: MarkdownUI
        product: MarkdownUI
```

- [ ] **Step 2: Create Info.plist**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
```

- [ ] **Step 3: Create Assets.xcassets/Contents.json**

```json
{
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
```

- [ ] **Step 4: Generate Xcode project**

Run: `cd /Users/baolisongshu/Developer/askme && xcodegen generate --spec project.yml`
Expected: `askme.xcodeproj` created.

---

### Task 2: Data Models

**Files:**
- Create: `askme/Sources/Models/Models.swift`

- [ ] **Step 1: Create Models.swift**

```swift
import Foundation

// MARK: - Provider

enum Provider: String, Codable, CaseIterable, Identifiable {
    case openclaw
    case hermes

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .openclaw: return "OpenClaw"
        case .hermes: return "Hermes"
        }
    }
}

// MARK: - Message

struct Message: Identifiable, Codable {
    let id: UUID
    let role: Role
    var content: String
    let timestamp: Date
    var isLoading: Bool

    enum Role: String, Codable {
        case user
        case assistant
    }

    init(id: UUID = UUID(), role: Role, content: String, timestamp: Date = Date(), isLoading: Bool = false) {
        self.id = id
        self.role = role
        self.content = content
        self.timestamp = timestamp
        self.isLoading = isLoading
    }
}

// MARK: - Session

struct Session: Identifiable, Codable {
    let id: UUID
    var provider: Provider
    var messages: [Message]
    let createdAt: Date
    var hermesSessionID: String?

    var title: String {
        guard let first = messages.first(where: { $0.role == .user })?.content else {
            return "新会话"
        }
        let trimmed = first.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count > 30 ? String(trimmed.prefix(30)) + "…" : trimmed
    }

    init(id: UUID = UUID(), provider: Provider, messages: [Message] = [], createdAt: Date = Date(), hermesSessionID: String? = nil) {
        self.id = id
        self.provider = provider
        self.messages = messages
        self.createdAt = createdAt
        self.hermesSessionID = hermesSessionID
    }
}

// MARK: - API Config

struct AIConfig: Codable {
    var openclawBaseURL: String
    var hermesBaseURL: String
    var authToken: String
    var openclawModel: String
    var hermesModel: String

    static let `default` = AIConfig(
        openclawBaseURL: "http://127.0.0.1:18642/v1",
        hermesBaseURL: "http://127.0.0.1:18642/hermes/v1",
        authToken: "",
        openclawModel: "openclaw",
        hermesModel: "hermes-agent"
    )
}
```

---

### Task 3: HotKey Manager

**Files:**
- Create: `askme/Sources/HotKey/HotKeyManager.swift`

- [ ] **Step 1: Create HotKeyManager.swift**

```swift
import Carbon
import Cocoa

final class HotKeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private let eventHandler: () -> Void

    // ⌥Tab: optionKey (0x000800) + kVK_Tab (0x30)
    private let keyCode: UInt32 = 0x30
    private let modifiers: UInt32 = UInt32(optionKey)

    init(eventHandler: @escaping () -> Void) {
        self.eventHandler = eventHandler
        installEventHandler()
    }

    deinit {
        unregister()
    }

    func register() -> Bool {
        guard hotKeyRef == nil else { return true }
        var id = EventHotKeyID(signature: 0x414D4B45, id: 1)
        let status = RegisterEventHotKey(keyCode, modifiers, id, GetEventDispatcherTarget(), 0, &hotKeyRef)
        return status == noErr
    }

    func unregister() {
        guard let ref = hotKeyRef else { return }
        UnregisterEventHotKey(ref)
        hotKeyRef = nil
    }

    private func installEventHandler() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetEventDispatcherTarget(),
            { (_, _, userData) -> OSStatus in
                guard let userData = userData else { return eventNotHandledErr }
                let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                manager.eventHandler()
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            nil
        )
    }
}
```

---

### Task 4: AI Service

**Files:**
- Create: `askme/Sources/Services/AIService.swift`

- [ ] **Step 1: Create AIService.swift**

```swift
import Foundation

// MARK: - Protocol

protocol AIService: AnyObject {
    func sendMessageStreaming(session: Session) -> AsyncThrowingStream<String, Error>
}

// MARK: - Errors

enum AIError: Error, LocalizedError {
    case invalidURL
    case httpError(Int)
    case noData
    case cancelled
    case networkError(Error)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "无效的 API 地址"
        case .httpError(let code): return "服务器错误 (HTTP \(code))"
        case .noData: return "未收到数据"
        case .cancelled: return "请求已取消"
        case .networkError(let e): return "网络错误: \(e.localizedDescription)"
        }
    }
}

// MARK: - SSE Parser

private func parseSSE(_ data: Data, yield: (String) -> Void) -> Bool {
    guard let event = String(data: data, encoding: .utf8) else { return false }
    var isDone = false
    for line in event.split(separator: "\n") {
        let s = String(line)
        guard s.hasPrefix("data: ") else { continue }
        let payload = String(s.dropFirst(6)).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" { isDone = true; continue }
        guard let json = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let delta = choices.first?["delta"] as? [String: Any],
              let content = delta["content"] as? String
        else { continue }
        yield(content)
    }
    return isDone
}

// MARK: - OpenClaw Service

final class OpenClawService: AIService {
    private let config: AIConfig

    init(config: AIConfig) {
        self.config = config
    }

    func sendMessageStreaming(session: Session) -> AsyncThrowingStream<String, Error> {
        guard let url = URL(string: "\(config.openclawBaseURL)/chat/completions") else {
            return AsyncThrowingStream { $0.finish(throwing: AIError.invalidURL) }
        }

        let messages = session.messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        let body: [String: Any] = [
            "model": config.openclawModel,
            "messages": messages,
            "stream": true
        ]

        return makeStreamingRequest(url: url, body: body, token: config.authToken)
    }
}

// MARK: - Hermes Service

final class HermesService: AIService {
    private let config: AIConfig
    private(set) var lastSessionID: String?
    private var sessionIDToUse: String?

    init(config: AIConfig, resumeSessionID: String? = nil) {
        self.config = config
        self.sessionIDToUse = resumeSessionID
    }

    func sendMessageStreaming(session: Session) -> AsyncThrowingStream<String, Error> {
        guard let url = URL(string: "\(config.hermesBaseURL)/chat/completions") else {
            return AsyncThrowingStream { $0.finish(throwing: AIError.invalidURL) }
        }

        let msgs = session.messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        var body: [String: Any] = ["messages": msgs]
        if let sid = sessionIDToUse {
            body["session_id"] = sid
        }

        return AsyncThrowingStream { continuation in
            Task {
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                if !self.config.authToken.isEmpty {
                    request.setValue("Bearer \(self.config.authToken)", forHTTPHeaderField: "Authorization")
                }
                request.httpBody = try JSONSerialization.data(withJSONObject: body)
                request.timeoutInterval = 180

                do {
                    let (data, response) = try await URLSession.shared.data(for: request)
                    guard let httpResponse = response as? HTTPURLResponse else {
                        continuation.finish(throwing: AIError.noData)
                        return
                    }
                    guard httpResponse.statusCode == 200 else {
                        continuation.finish(throwing: AIError.httpError(httpResponse.statusCode))
                        return
                    }
                    guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                        continuation.finish(throwing: AIError.noData)
                        return
                    }
                    // Extract session_id for multi-turn
                    if let sid = json["session_id"] as? String {
                        self.lastSessionID = sid
                        self.sessionIDToUse = sid
                    }
                    // Extract content
                    if let choices = json["choices"] as? [[String: Any]],
                       let message = choices.first?["message"] as? [String: Any],
                       let content = message["content"] as? String {
                        continuation.yield(content)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}

// MARK: - Shared Streaming Request

private func makeStreamingRequest(url: URL, body: [String: Any], token: String) -> AsyncThrowingStream<String, Error> {
    AsyncThrowingStream { continuation in
        let task = Task {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !token.isEmpty {
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.timeoutInterval = 180

            do {
                let (asyncBytes, response) = try await URLSession.shared.bytes(for: request)
                guard let httpResponse = response as? HTTPURLResponse else {
                    continuation.finish(throwing: AIError.noData); return
                }
                guard httpResponse.statusCode == 200 else {
                    continuation.finish(throwing: AIError.httpError(httpResponse.statusCode)); return
                }

                var buffer = Data()
                for try await byte in asyncBytes {
                    if Task.isCancelled { continuation.finish(throwing: AIError.cancelled); return }
                    buffer.append(byte)
                    let count = buffer.count
                    if count >= 2 && buffer[count-2] == 0x0A && buffer[count-1] == 0x0A {
                        let done = parseSSE(buffer.dropLast(2)) { continuation.yield($0) }
                        buffer = Data()
                        if done { break }
                    }
                }
                continuation.finish()
            } catch is CancellationError {
                continuation.finish(throwing: AIError.cancelled)
            } catch {
                continuation.finish(throwing: AIError.networkError(error))
            }
        }
        continuation.onTermination = { _ in task.cancel() }
    }
}
```

---

### Task 5: Session Storage

**Files:**
- Create: `askme/Sources/Services/SessionStorage.swift`

- [ ] **Step 1: Create SessionStorage.swift**

```swift
import Foundation

final class SessionStorage {
    private let fileManager = FileManager.default
    private let configDir: URL
    private let sessionsDir: URL
    private let configPath: URL

    init() {
        let home = fileManager.homeDirectoryForCurrentUser
        configDir = home.appendingPathComponent(".askme")
        sessionsDir = configDir.appendingPathComponent("sessions")
        configPath = configDir.appendingPathComponent("config.json")
        try? fileManager.createDirectory(at: sessionsDir, withIntermediateDirectories: true)
    }

    // MARK: - Config

    func loadConfig() -> AIConfig {
        guard let data = try? Data(contentsOf: configPath),
              let config = try? JSONDecoder().decode(AIConfig.self, from: data)
        else { return .default }
        return config
    }

    func saveConfig(_ config: AIConfig) {
        guard let data = try? JSONEncoder().encode(config) else { return }
        try? data.write(to: configPath)
    }

    // MARK: - Session Export

    func saveSessionToMD(_ session: Session) {
        let df = ISO8601DateFormatter()
        df.formatOptions = [.withFullDate, .withTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
        let dateStr = df.string(from: session.createdAt)
            .replacingOccurrences(of: ":", with: "-")
        let safeTitle = session.title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let filename = "\(dateStr)-\(safeTitle).md"
        let path = sessionsDir.appendingPathComponent(filename)

        var md = "# \(session.title)\n\n"
        md += "**时间**: \(session.createdAt.formatted())\n"
        md += "**Provider**: \(session.provider.displayName)\n"
        if let sid = session.hermesSessionID {
            md += "**Session ID**: \(sid)\n"
        }
        md += "\n---\n\n"

        for msg in session.messages {
            let roleLabel = msg.role == .user ? "👤 **You**" : "🤖 **Assistant**"
            md += "\(roleLabel) (\(msg.timestamp.formatted(date: .omitted, time: .shortened)))\n\n"
            md += "\(msg.content)\n\n"
        }

        try? md.write(to: path, atomically: true, encoding: .utf8)
    }
}
```

---

### Task 6: Overlay Panel

**Files:**
- Create: `askme/Sources/Overlay/OverlayPanel.swift`

- [ ] **Step 1: Create OverlayPanel.swift**

```swift
import AppKit
import SwiftUI

final class OverlayPanel: NSPanel {
    convenience init(contentView: NSView) {
        let rect = Self.centeredRect(width: 680, height: 500)
        self.init(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isOpaque = false
        self.backgroundColor = NSColor.clear
        self.hasShadow = true
        self.isMovableByBackground = false
        self.hidesOnDeactivate = false
        self.contentView = contentView
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    static func centeredRect(width: CGFloat, height: CGFloat) -> NSRect {
        guard let screen = NSScreen.main?.visibleFrame else {
            return NSRect(x: 0, y: 0, width: width, height: height)
        }
        let x = screen.midX - width / 2
        let y = screen.midY - height / 2 + 80
        return NSRect(x: x, y: y, width: width, height: height)
    }

    func recenter() {
        setFrame(Self.centeredRect(width: frame.width, height: frame.height), display: true)
    }
}
```

---

### Task 7: Content View (SwiftUI)

**Files:**
- Create: `askme/Sources/Overlay/ContentView.swift`

- [ ] **Step 1: Create ContentView.swift**

```swift
import SwiftUI
import MarkdownUI

struct ContentView: View {
    @State private var provider: Provider = .openclaw
    @State private var input: String = ""
    @State private var messages: [Message] = []
    @State private var isLoading = false
    @State private var hermesSessionID: String?
    @State private var config: AIConfig
    @State private var showConfig = false
    @FocusState private var isInputFocused: Bool

    private let storage = SessionStorage()

    init() {
        let cfg = SessionStorage().loadConfig()
        _config = State(initialValue: cfg)
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            messageList
            inputBar
        }
        .background(VisualEffectBackground())
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.08), lineWidth: 1))
        .onExitCommand { closeAndSave() }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 8) {
            Picker("", selection: $provider.onUpdate(providerChanged)) {
                ForEach(Provider.allCases) { p in
                    Text(p.displayName).tag(p)
                }
            }
            .pickerStyle(.menu)
            .frame(width: 120)
            .disabled(isLoading)

            Spacer()

            Button(action: { showConfig.toggle() }) {
                Image(systemName: "gearshape").font(.caption)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showConfig) { configPopover }

            Button("新建") { closeAndSave(); resetSession() }
                .buttonStyle(.plain)
                .font(.callout)
                .disabled(messages.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Config Popover

    private var configPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("API 配置").font(.headline)
            Group {
                TextField("OpenClaw URL", text: $config.openclawBaseURL)
                TextField("Hermes URL", text: $config.hermesBaseURL)
                SecureField("Auth Token", text: $config.authToken)
                TextField("OpenClaw 模型", text: $config.openclawModel)
                TextField("Hermes 模型", text: $config.hermesModel)
            }
            .textFieldStyle(.roundedBorder)
            .font(.callout)
            HStack {
                Spacer()
                Button("保存并关闭") {
                    storage.saveConfig(config)
                    showConfig = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(width: 320)
    }

    // MARK: - Message List

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if messages.isEmpty {
                        emptyState
                    } else {
                        ForEach(messages) { msg in
                            MessageBubble(message: msg, provider: provider)
                                .id(msg.id)
                        }
                    }
                }
                .padding(16)
            }
            .onChange(of: messages.count) { _, _ in
                if let last = messages.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "text.bubble").font(.largeTitle).foregroundStyle(.secondary)
            Text("输入问题开始对话").foregroundStyle(.secondary)
            Text("Enter 发送 · ⌥Tab 唤起 · Esc 关闭").font(.caption).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Input Bar

    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField("输入问题...", text: $input)
                .textFieldStyle(.plain)
                .font(.body)
                .disabled(isLoading)
                .focused($isInputFocused)
                .onSubmit(of: .text) { send() }

            if isLoading {
                ProgressView().scaleEffect(0.7).frame(width: 20)
            } else {
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill").font(.title2)
                }
                .buttonStyle(.plain)
                .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
                .keyboardShortcut(.return, modifiers: [])
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Send

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isLoading else { return }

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
                // Persist Hermes session ID for multi-turn context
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

    private func finalizeMessage(content: String) {
        if let idx = messages.lastIndex(where: { $0.isLoading }) {
            messages[idx].content = content
            messages[idx].isLoading = false
        }
        isLoading = false
    }

    private var currentSession: Session {
        Session(provider: provider, messages: messages, hermesSessionID: hermesSessionID)
    }

    // MARK: - Session Management

    func closeAndSave() {
        guard !messages.isEmpty else { return }
        let session = currentSession
        storage.saveSessionToMD(session)
    }

    func resetSession() {
        messages = []
        hermesSessionID = nil
        provider = .openclaw
    }

    func resetAndFocus() {
        closeAndSave()
        resetSession()
        isInputFocused = true
    }

    private func providerChanged(_ newProvider: Provider) {
        // Provider change doesn't reset messages, but changes backend for next send
    }
}

// MARK: - Message Bubble

struct MessageBubble: View {
    let message: Message
    let provider: Provider

    var body: some View {
        HStack {
            if message.role == .user { Spacer(minLength: 40) }
            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 4) {
                Text(message.role == .user ? "你" : provider.displayName)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if message.isLoading && message.content.isEmpty {
                    ProgressView().scaleEffect(0.8).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Markdown(message.content)
                        .markdownTheme(.basic)
                        .textSelection(.enabled)
                }
            }
            .padding(12)
            .background(message.role == .user ? Color.accentColor.opacity(0.1) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            if message.role == .assistant { Spacer(minLength: 40) }
        }
    }
}

// MARK: - VisualEffect Background

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .sidebar
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

// MARK: - Binding Extension

extension Binding where Value: Equatable {
    func onUpdate(_ action: @escaping (Value) -> Void) -> Binding<Value> {
        Binding(get: { self.wrappedValue }, set: { newValue in
            if newValue != self.wrappedValue {
                action(newValue)
            }
            self.wrappedValue = newValue
        })
    }
}
```

---

### Task 8: App Entry Point

**Files:**
- Create: `askme/Sources/App/Entry.swift`

- [ ] **Step 1: Create Entry.swift**

```swift
import SwiftUI
import AppKit

@main
struct AskMeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var overlayPanel: OverlayPanel?
    private var contentView: ContentView?
    private var hotKeyManager: HotKeyManager?
    private var isPanelVisible = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let contentView = ContentView()
        self.contentView = contentView

        let hostingView = NSHostingView(rootView: contentView)
        hostingView.wantsLayer = true
        hostingView.layer?.cornerRadius = 14
        hostingView.layer?.masksToBounds = true

        let visualEffect = NSVisualEffectView()
        visualEffect.material = .sidebar
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 14
        visualEffect.layer?.masksToBounds = true

        hostingView.frame = visualEffect.bounds
        hostingView.autoresizingMask = [.width, .height]
        visualEffect.addSubview(hostingView)

        let panel = OverlayPanel(contentView: visualEffect)
        self.overlayPanel = panel

        // Register hotkey
        hotKeyManager = HotKeyManager(eventHandler: { [weak self] in
            self?.togglePanel()
        })
        _ = hotKeyManager?.register()
    }

    private func togglePanel() {
        guard let panel = overlayPanel else { return }

        if isPanelVisible {
            // Save and hide
            contentView?.closeAndSave()
            panel.orderOut(nil)
            isPanelVisible = false
            // Allow other apps to become active
            NSApp.hide(nil)
        } else {
            // Show
            panel.recenter()
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            isPanelVisible = true
            // Reset session for new interaction
            DispatchQueue.main.async { [weak self] in
                self?.contentView?.resetAndFocus()
            }
        }
    }
}
```

---

### Task 9: Generate & Build

- [ ] **Step 1: Generate Xcode project**

```bash
cd /Users/baolisongshu/Developer/askme
xcodegen generate --spec project.yml
```

Expected: `askme.xcodeproj` generated and appears in Finder.

- [ ] **Step 2: Build the app**

```bash
xcodebuild -project askme.xcodeproj -scheme askme -destination "platform=macOS" build
```

Expected: Build succeeds. The `.app` bundle appears in `DerivedData`.

- [ ] **Step 3: Run the app (manual)**

Open `askme.xcodeproj` in Xcode, select the `askme` scheme, and run. The app should start with no visible window. Press ⌥Tab to see the overlay.
