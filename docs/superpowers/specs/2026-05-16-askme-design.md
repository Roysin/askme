# askme — Spotlight 式 AI 提问浮层

## 概述

macOS 纯浮层应用，全局快捷键唤起输入框，连接 OpenClaw / Hermes 本地后端，流式 Markdown 回复。

## 交互

- **唤起**: `⌥Tab` 全局快捷键显示/隐藏浮层
- **输入**: 浮层出现后输入框自动聚焦，`Enter` 发送
- **回复**: SSE 流式 Markdown 渲染在输入框下方（代码高亮、列表、表格）
- **多轮**: 浮层不关闭时可继续追问（同一会话保持上下文）
- **关闭**: `Esc` 关闭 → 当前会话自动存档到 `~/.askme/sessions/*.md`，下次打开新会话
- **退出**: `Cmd+Q` 退出应用

## UI 布局

```
┌──────────────────────────────────────────┐
│  OpenClaw ▼  │  ┌─ 输入框 ──────────┐ ⏎ │
│              │  └────────────────────┘   │
│  ┌────────────────────────────────────┐  │
│  │ 回复区 (Markdown 流式)              │  │
│  │                                    │  │
│  └────────────────────────────────────┘  │
└──────────────────────────────────────────┘
```

- 圆角毛玻璃浮层，居中屏幕，680×480
- 顶部：Provider 切换下拉 + 输入框 + 发送按钮
- 中部：可滚动 Markdown 回复区
- 无 dock 图标，无菜单栏，纯后台进程

## 架构

```
AskMeApp (@main, .accessory)
  └─ AppDelegate
       ├─ HotKeyManager (Carbon RegisterEventHotKey, ⌥Tab)
       └─ OverlayPanel (NSPanel, .nonactivatingPanel)
            └─ ContentView (SwiftUI)
                 ├─ ProviderPicker → Provider enum
                 ├─ InputView → AIService.sendMessageStreaming()
                 └─ MessageListView → MarkdownUI
```

## 数据流

```
Input → ContentView → AIService.sendMessageStreaming(session: Session)
     → HTTP POST (stream: true) → SSE 解析
     → 逐块 yield(content) → @Published messages 追加
     → MarkdownUI 实时渲染
     → 关闭浮层 → SessionStorage.saveToMD() → ~/.askme/sessions/date-title.md
```

## 模型

```
Provider: openclaw | hermes
Message: { id, role, content(markdown), timestamp, isLoading }
Session: { id, provider, messages[], createdAt }
AIConfig: { openclawBaseURL, hermesBaseURL, authToken, modelNames }
```

## 后端 API

- OpenClaw: `POST {baseURL}/v1/chat/completions` (OpenAI 兼容)
- Hermes:  `POST {baseURL}/hermes/v1/chat/completions` (额外传 session_id)
- 均支持 SSE 流式，Bearer token 认证
- 默认连接 `http://127.0.0.1:18642`

## 存储

- `~/.askme/config.json` — API 配置
- `~/.askme/sessions/YYYY-MM-DD-HHmmss-title.md` — 会话存档

## 技术栈

- macOS 14.0+, Swift 6, SwiftUI + AppKit
- MarkdownUI (Swift Package) 渲染
- Carbon RegisterEventHotKey 全局快捷键
