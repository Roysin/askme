				import SwiftUI
import AppKit
import ServiceManagement
import MarkdownUI
import OSLog

// MARK: - State Debug Logging

private let scrollLog = Logger(subsystem: "com.baolisongshu.askme", category: "scroll")

// MARK: - Design Tokens

private extension Color {
    /// Sapphire blue accent
    static let accent = Color(red: 0.486, green: 0.227, blue: 0.929) // #7C3AED
}

// MARK: - Content View

struct ContentView: View {
    /// Messages captured for window mode transfer
    static var pendingMessages: [Message] = []

    @State private var provider: Provider = .openclaw
    @State private var input: String = ""
    @State var messages: [Message] = []
    @State private var isLoading = false
    @State private var hermesSessionID: String?
    @State private var config: AIConfig
    @State private var showConfig = false
    @State private var isAtBottom = true
    @State private var appKitScrollTrigger = 0
    @FocusState private var isInputFocused: Bool

    var onPinChange: ((Bool) -> Void)?
    var onResetPosition: (() -> Void)?
    var onToggleMode: (() -> Void)?
    var onEscPressed: (() -> Void)?

    @State private var isPinned = false {
        didSet { onPinChange?(isPinned) }
    }

    private let storage = SessionStorage()

    init(messages: [Message] = []) {
        let cfg = SessionStorage().loadConfig()
        _config = State(initialValue: cfg)
        if !messages.isEmpty {
            print("[askme] ContentView init with \(messages.count) messages")
            _messages = State(initialValue: messages)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            divider
            messageList
            divider
            inputBar
        }
        .background(Color.clear)
        .environment(\.colorScheme, .dark)
        .environment(\.openURL, OpenURLAction { url in
            NSWorkspace.shared.open(url)
            return .handled
        })
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
        .onExitCommand {
            if !isPinned { closeAndSave() }
            onEscPressed?()
        }
    }

    private var divider: some View {
        Color.white.opacity(0.06).frame(height: 1)
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 4) {
            // Provider pills
            HStack(spacing: 0) {
                ForEach(Provider.allCases) { p in
                    Button(action: { provider = p }) {
                        Text(p.displayName)
                            .font(.system(size: 11, weight: provider == p ? .semibold : .regular))
                            .foregroundStyle(provider == p ? .white : .secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(
                                provider == p
                                    ? Color.accent.opacity(0.85)
                                    : Color.clear
                            )
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(Color.white.opacity(0.05))
            .clipShape(Capsule())

            Spacer(minLength: 4)

            // Pin
            Button(action: { isPinned.toggle() }) {
                Image(systemName: isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 11))
                    .foregroundStyle(isPinned ? Color.accent : .secondary)
                    .frame(width: 26, height: 22)
                    .rotationEffect(.degrees(isPinned ? 0 : 45))
                    .animation(.easeInOut(duration: 0.2), value: isPinned)
            }
            .buttonStyle(.plain)
            .help(isPinned ? "已固定" : "固定面板")

            // Window mode toggle
            Button(action: { onToggleMode?() }) {
                Image(systemName: "macwindow")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 22)
            }
            .buttonStyle(.plain)
            .help("切换到窗口模式")

            // Settings
            Button(action: { showConfig.toggle() }) {
                Image(systemName: "gearshape")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 22)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showConfig) { configPopover }

            // Reset position
            Button(action: { onResetPosition?() }) {
                Image(systemName: "dot.circle.and.cursorarrow")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 22)
            }
            .buttonStyle(.plain)
            .help("重置位置")

            // History
            Button(action: openHistory) {
                Image(systemName: "folder")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 22)
            }
            .buttonStyle(.plain)
            .help("历史记录")

            // New session
            Button(action: saveAndReset) {
                Image(systemName: "plus.message")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 22)
            }
            .buttonStyle(.plain)
            .disabled(messages.isEmpty)
            .opacity(messages.isEmpty ? 0.3 : 1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(WindowDragHandle())
    }

    // MARK: - Config Popover

    private var configPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("API 配置")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)

            Group {
                labeledField("OpenClaw URL", text: $config.openclawBaseURL)
                labeledField("Hermes URL", text: $config.hermesBaseURL)
                labeledField("OpenClaw Token", text: $config.openclawToken, secure: true)
                labeledField("Hermes Token", text: $config.hermesToken, secure: true)
                labeledField("OpenClaw 模型", text: $config.openclawModel)
                labeledField("Hermes 模型", text: $config.hermesModel)
            }

            Divider()
                .background(Color.white.opacity(0.06))

            Toggle(isOn: Binding(
                get: { SMAppService.mainApp.status == .enabled },
                set: { enabled in
                    do {
                        if enabled {
                            try SMAppService.mainApp.register()
                        } else {
                            try SMAppService.mainApp.unregister()
                        }
                    } catch {
                        print("launch at login: \(error)")
                    }
                }
            )) {
                HStack(spacing: 6) {
                    Image(systemName: "power")
                        .font(.system(size: 10))
                    Text("开机自启动")
                        .font(.system(size: 12))
                }
                .foregroundStyle(.primary)
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            HStack {
                Spacer()
                Button("保存") {
                    storage.saveConfig(config)
                    showConfig = false
                }
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background(Color.accent)
                .foregroundStyle(.white)
                .clipShape(Capsule())
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(14)
        .frame(width: 300)
    }

    private func labeledField(_ label: String, text: Binding<String>, secure: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
            if secure {
                SecureField("", text: text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            } else {
                TextField("", text: text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    // MARK: - Message List

    private var messageList: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if messages.isEmpty {
                            emptyState
                        } else {
                            ForEach(messages) { msg in
                                MessageBubble(message: msg, provider: provider, onAction: handleInteractiveAction)
                                    .id(msg.id)
                                    .transition(.asymmetric(
                                        insertion: .move(edge: .bottom).combined(with: .opacity),
                                        removal: .opacity
                                    ))
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)

                    ScrollPositionTracker(isAtBottom: $isAtBottom, scrollTrigger: $appKitScrollTrigger)
                        .frame(width: 0, height: 0)
                }

                // Floating "scroll to bottom" button
                if !isAtBottom {
                    Button(action: {
                        appKitScrollTrigger += 1
                    }) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 32, height: 32)
                            .background(Color.accent.opacity(0.85))
                            .clipShape(Circle())
                            .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
                    }
                    .buttonStyle(.plain)
                    .padding(10)
                    .transition(.scale.combined(with: .opacity))
                    .animation(.easeOut(duration: 0.2), value: isAtBottom)
                }
            }
            // Streaming — keep scrolled to bottom if user is already at bottom
            .onChange(of: messages.last?.content.count ?? 0) { old, new in
                guard isAtBottom, let lastMsg = messages.last else {
                    if !(isAtBottom) {
                        scrollLog.debug("onChange SKIP (not at bottom): old=\(old) new=\(new) isAtBottom=\(self.isAtBottom)")
                    }
                    return
                }
                scrollLog.debug("onChange SCROLL: old=\(old) new=\(new) lastId=\(lastMsg.id.uuidString.prefix(8))")
                proxy.scrollTo(lastMsg.id, anchor: .bottom)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: "sparkle.magnifyingglass")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Color.accent.opacity(0.5))
            Text("有什么想问的？")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
            Text("输入问题 · Return 发送")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.3))
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Input Bar

    private var inputBar: some View {
        HStack(spacing: 8) {
            if isLoading {
                TypingIndicator()
                    .frame(width: 28)
            } else {
                Button(action: send) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(input.trimmingCharacters(in: .whitespaces).isEmpty ? .gray : .white)
                        .frame(width: 28, height: 28)
                        .background(
                            input.trimmingCharacters(in: .whitespaces).isEmpty
                                ? Color.clear
                                : Color.accent
                        )
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
                .keyboardShortcut(.return, modifiers: [])
            }

            TextField("", text: $input, prompt: placeholder)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .focused($isInputFocused)
                .onSubmit(of: .text) { send() }
                .disabled(isLoading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.white.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(isInputFocused ? Color.accent.opacity(0.25) : Color.white.opacity(0.06), lineWidth: 1)
                )
        )
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var placeholder: Text {
        Text("输入问题…")
            .foregroundColor(.gray)
    }

    // MARK: - Send

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isLoading else { return }

        scrollLog.debug("send BEGIN: msgCount=\(self.messages.count) trigger=\(self.appKitScrollTrigger) isAtBottom=\(self.isAtBottom)")

        messages.append(Message(role: .user, content: text))
        input = ""
        messages.append(Message(role: .assistant, content: "", isLoading: true))
        Self.pendingMessages = messages

        // AppKit scroll — fires on next tick via ScrollPositionTracker
        appKitScrollTrigger += 1
        isLoading = true

        scrollLog.debug("send AFTER: msgCount=\(self.messages.count) trigger=\(self.appKitScrollTrigger) isLoading=\(self.isLoading)")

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
                    Self.pendingMessages = messages
                }
                isLoading = false
            }
        }
    }

    /// Called when user taps a checkbox or quick button
    private func handleInteractiveAction(_ text: String) {
        messages.append(Message(role: .user, content: text))
        messages.append(Message(role: .assistant, content: "", isLoading: true))
        Self.pendingMessages = messages
        isLoading = true
        appKitScrollTrigger += 1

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
                    Self.pendingMessages = messages
                }
                isLoading = false
            }
        }
    }

    private func finalizeMessage(content: String) {
        if let idx = messages.lastIndex(where: { $0.isLoading }) {
            messages[idx].content = content
            messages[idx].isLoading = false
            Self.pendingMessages = messages
            scrollLog.debug("finalize: idx=\(idx) contentLen=\(content.count) isAtBottom=\(self.isAtBottom)")
        }
        isLoading = false
    }

    private var currentSession: Session {
        Session(provider: provider, messages: messages.filter { !$0.isLoading }, hermesSessionID: hermesSessionID)
    }

    // MARK: - History

    private func openHistory() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let url = home.appendingPathComponent(".askme/sessions")
        NSWorkspace.shared.open(url)
    }

    // MARK: - Session

    func closeAndSave() {
        guard !messages.isEmpty else { return }
        storage.saveSessionToMD(currentSession)
    }

    func saveAndReset() {
        closeAndSave()
        messages = []
        hermesSessionID = nil
    }

    func resetAndFocus() {
        messages = []
        hermesSessionID = nil
        isInputFocused = true
    }
}

// MARK: - Interactive Views

struct CheckboxRow: View {
    let checked: Bool
    let label: String
    let onTap: (String) -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 13))
                .foregroundStyle(checked ? Color.accent : .secondary)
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

// MARK: - Message Bubble

struct MessageBubble: View {
    let message: Message
    let provider: Provider
    let onAction: ((String) -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if message.role == .user {
                Spacer(minLength: 48)
            } else {
                Circle()
                    .fill(Color.accent.opacity(0.7))
                    .frame(width: 6, height: 6)
                    .padding(.top, 6)
            }

            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 5) {
                HStack(spacing: 4) {
                    if message.role == .user {
                        Text("你")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color.accent.opacity(0.8))
                    } else {
                        Text(provider.displayName)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.tertiary)
                    }
                }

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
                                onAction?(text)
                            }
                        case .quickButtons(let labels):
                            QuickButtonRow(labels: labels) { label in
                                onAction?(label)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)

            if message.role == .assistant {
                Spacer(minLength: 48)
            }
        }
    }
}

// MARK: - Dark Markdown Theme

nonisolated(unsafe) private let darkTheme = MarkdownUI.Theme.basic

// MARK: - Typing Indicator

struct TypingIndicator: View {
    @State private var phase = 0

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3) { i in
                Circle()
                    .fill(Color.accent.opacity(0.5))
                    .frame(width: 5, height: 5)
                    .scaleEffect(phase == i ? 1.0 : 0.5)
                    .animation(
                        .easeInOut(duration: 0.4)
                            .repeatForever(autoreverses: true)
                            .delay(Double(i) * 0.15),
                        value: phase
                    )
            }
        }
        .onAppear { phase = 2 }
    }
}
