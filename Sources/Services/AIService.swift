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
    case toolCallsCancelled

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "无效的 API 地址"
        case .httpError(let code): return "服务器错误 (HTTP \(code))"
        case .noData: return "未收到数据"
        case .cancelled: return "请求已取消"
        case .networkError(let e): return "网络错误: \(e.localizedDescription)"
        case .toolCallsCancelled: return "工具调用已取消"
        }
    }
}

// MARK: - Interactive Format Prompt

private let interactivePrompt = """
【硬性规定】你的回复必须以JSON组件开头，格式：{"component":"组件名","props":{字段}}。禁止输出markdown。

规则（违反以下规则将导致系统错误）：
1. 【天气】→ 回复必须以 {"component":"WeatherCard","props":{"location":"城市","temperature":"温度","condition":"天气","humidity":"湿度","wind":"风力","suggestion":"建议"}} 开头
2. 【推荐选项】→ 回复必须以 {"component":"ActionCard","props":{"title":"标题","subtitle":"描述","actions":[{"label":"选项一","action":"opt1"},{"label":"选项二","action":"opt2"}]}} 开头
3. 【待办/清单/任务】→ 回复必须以 {"component":"TaskList","props":{"tasks":[{"id":"1","label":"事项","checked":false}]}} 开头
4. 【结构化数据】→ 回复必须以 {"component":"DataCard","props":{"title":"标题","items":[{"label":"字段","value":"值"}]}} 开头
5. 【多步骤流程】→ 回复必须以 {"component":"ProgressTracker","props":{"steps":[{"label":"步骤名","status":"pending|active|completed"}],"currentStep":0}} 开头

先输出JSON，再输出说明文字。JSON不要用```包裹。
"""

// MARK: - Tool Call Types

/// Single tool call from API response
struct ToolCallChunk {
    let index: Int
    var id: String
    var name: String
    var arguments: String
}

/// Complete tool call info
struct ToolCall {
    let id: String
    let name: String
    let arguments: String
    
    /// Parse arguments JSON into component JSON
    func toComponentJSON() -> String? {
        guard let argsData = arguments.data(using: .utf8),
              let args = try? JSONSerialization.jsonObject(with: argsData) as? [String: Any],
              let componentName = toolNameToComponent(name)
        else { return nil }
        
        var props = args
        props["component"] = componentName
        return jsonString(from: props)
    }
    
    /// Map tool name to component name
    private func toolNameToComponent(_ toolName: String) -> String? {
        let map: [String: String] = [
            "render_weather_card": "WeatherCard",
            "render_action_card": "ActionCard",
            "render_quick_replies": "QuickReplies",
            "render_confirm_dialog": "ConfirmDialog",
            "render_task_list": "TaskList",
            "render_progress_tracker": "ProgressTracker",
            "render_data_card": "DataCard",
            "render_date_picker": "DatePicker",
            "render_select_picker": "SelectPicker",
        ]
        return map[toolName]
    }
    
    private func jsonString(from dict: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: dict, options: []),
              let str = String(data: data, encoding: .utf8)
        else { return nil }
        return str
    }
}

// MARK: - SSE Parser

private struct SSEResult {
    var textContent: String = ""
    var toolCalls: [Int: ToolCallChunk] = [:]
    var finishReason: String?
    
    var hasToolCalls: Bool { !toolCalls.isEmpty }
    var isDone: Bool = false
}

private func parseSSEChunk(_ data: Data, state: inout SSEResult) -> String? {
    guard let event = String(data: data, encoding: .utf8) else { return nil }
    
    for line in event.split(separator: "\n") {
        let s = String(line)
        guard s.hasPrefix("data: ") else { continue }
        let payload = String(s.dropFirst(6)).trimmingCharacters(in: .whitespaces)
        
        if payload == "[DONE]" {
            state.isDone = true
            continue
        }
        
        guard let json = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let choice = choices.first
        else { continue }
        
        // Check finish reason
        if let finish = choice["finish_reason"] as? String, !finish.isEmpty, finish != "null" {
            state.finishReason = finish
        }
        
        guard let delta = choice["delta"] as? [String: Any] else { continue }
        
        // Regular content
        if let content = delta["content"] as? String, !content.isEmpty {
            state.textContent += content
            return content
        }
        
        // Tool calls
        if let toolCalls = delta["tool_calls"] as? [[String: Any]] {
            for tc in toolCalls {
                guard let index = tc["index"] as? Int else { continue }
                
                var chunk = state.toolCalls[index] ?? ToolCallChunk(index: index, id: "", name: "", arguments: "")
                
                if let id = tc["id"] as? String, !id.isEmpty {
                    chunk.id = id
                }
                if let function = tc["function"] as? [String: Any] {
                    if let name = function["name"] as? String, !name.isEmpty {
                        chunk.name = name
                    }
                    if let args = function["arguments"] as? String, !args.isEmpty {
                        chunk.arguments += args
                    }
                }
                
                state.toolCalls[index] = chunk
            }
        }
    }
    
    return nil
}

// MARK: - Tool Call Result Builder

private func buildComponentJSON(from toolCalls: [Int: ToolCallChunk]) -> String? {
    guard !toolCalls.isEmpty else { return nil }
    
    var components: [String] = []
    
    for (_, tc) in toolCalls.sorted(by: { $0.key < $1.key }) {
        let toolCall = ToolCall(id: tc.id, name: tc.name, arguments: tc.arguments)
        if let json = toolCall.toComponentJSON() {
            components.append(json)
        }
    }
    
    if components.isEmpty { return nil }
    
    return components.joined(separator: "\n")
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

        var msgs: [[String: Any]] = session.messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        // Inject instruction into user message (Gateway strips system messages)
        if var lastUser = msgs.last(where: { $0["role"] as? String == "user" }),
           let content = lastUser["content"] as? String {
            lastUser["content"] = interactivePrompt + "\n\n" + content
            if let idx = msgs.lastIndex(where: { $0["role"] as? String == "user" }) {
                msgs[idx] = lastUser
            }
        }

        var bodyDict: [String: Any] = [
            "model": config.openclawModel,
            "messages": msgs,
            "stream": true
        ]

        guard let bodyData = try? JSONSerialization.data(withJSONObject: bodyDict) else {
            return AsyncThrowingStream { $0.finish(throwing: AIError.noData) }
        }

        return makeStreamingToolRequest(url: url, bodyData: bodyData, token: config.openclawToken)
    }
}

// MARK: - Hermes Service

final class HermesService: AIService, @unchecked Sendable {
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
        var bodyDict: [String: Any] = ["messages": msgs, "stream": true]
        if let sid = sessionIDToUse {
            bodyDict["session_id"] = sid
        }
        
        guard let bodyData = try? JSONSerialization.data(withJSONObject: bodyDict) else {
            return AsyncThrowingStream { $0.finish(throwing: AIError.noData) }
        }

        return makeStreamingToolRequest(url: url, bodyData: bodyData, token: config.hermesToken)
    }
}

// MARK: - Shared Streaming Request with Tool Calls

private func makeStreamingToolRequest(url: URL, bodyData: Data, token: String) -> AsyncThrowingStream<String, Error> {
    AsyncThrowingStream { continuation in
        let task = Task {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !token.isEmpty {
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
            request.httpBody = bodyData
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
                var sseState = SSEResult()
                var hasYieldedToolComponent = false

                for try await byte in asyncBytes {
                    if Task.isCancelled { continuation.finish(throwing: AIError.cancelled); return }
                    buffer.append(byte)
                    let count = buffer.count
                    if count >= 2 && buffer[count-2] == 0x0A && buffer[count-1] == 0x0A {
                        let chunk = parseSSEChunk(buffer.dropLast(2), state: &sseState)
                        buffer = Data()
                        
                        if let text = chunk {
                            continuation.yield(text)
                        }
                        
                        if sseState.isDone { break }
                    }
                }
                
                // Check for unhandled tool calls at the end of stream
                if sseState.hasToolCalls, let componentJSON = buildComponentJSON(from: sseState.toolCalls) {
                    continuation.yield("\n" + componentJSON)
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
