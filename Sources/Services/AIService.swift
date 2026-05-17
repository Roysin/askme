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

// MARK: - Tool Definitions

nonisolated(unsafe) private let checkboxTool: [String: Any] = [
    "type": "function",
    "function": [
        "name": "checkbox_list",
        "description": "Display a list of checkable options when presenting choices or todo items",
        "parameters": [
            "type": "object",
            "properties": [
                "items": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "properties": [
                            "label": ["type": "string"],
                            "checked": ["type": "boolean"]
                        ],
                        "required": ["label", "checked"]
                    ]
                ]
            ],
            "required": ["items"]
        ]
    ]
]

nonisolated(unsafe) private let quickButtonsTool: [String: Any] = [
    "type": "function",
    "function": [
        "name": "quick_buttons",
        "description": "Show suggested follow-up buttons at the end of your response",
        "parameters": [
            "type": "object",
            "properties": [
                "labels": [
                    "type": "array",
                    "items": ["type": "string"]
                ]
            ],
            "required": ["labels"]
        ]
    ]
]

nonisolated(unsafe) private let tools: [[String: Any]] = [checkboxTool, quickButtonsTool]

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

        let msgs = session.messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        let bodyDict: [String: Any] = [
            "model": config.openclawModel,
            "messages": msgs,
            "stream": true,
            "tools": tools
        ]

        guard let bodyData = try? JSONSerialization.data(withJSONObject: bodyDict) else {
            return AsyncThrowingStream { $0.finish(throwing: AIError.noData) }
        }

        return makeStreamingRequest(url: url, bodyData: bodyData, token: config.openclawToken)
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

        return makeStreamingRequest(url: url, bodyData: bodyData, token: config.hermesToken)
    }
}

// MARK: - Shared Streaming Request

private func makeStreamingRequest(url: URL, bodyData: Data, token: String) -> AsyncThrowingStream<String, Error> {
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
                var toolArgs: [Int: (name: String, args: String)] = [:]
                var finishReason: String?

                for try await byte in asyncBytes {
                    if Task.isCancelled { continuation.finish(throwing: AIError.cancelled); return }
                    buffer.append(byte)
                    let count = buffer.count
                    guard count >= 2 && buffer[count-2] == 0x0A && buffer[count-1] == 0x0A else { continue }

                    let eventData = buffer.dropLast(2)
                    buffer = Data()
                    guard let event = String(data: eventData, encoding: .utf8) else { continue }

                    for line in event.split(separator: "\n") {
                        let s = String(line)
                        guard s.hasPrefix("data: ") else { continue }
                        let payload = String(s.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                        if payload == "[DONE]" {
                            if finishReason == nil { finishReason = "stop" }
                            break
                        }
                        guard let json = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
                              let choices = json["choices"] as? [[String: Any]],
                              let choice = choices.first else { continue }
                        if let fr = choice["finish_reason"] as? String, !fr.isEmpty {
                            finishReason = fr
                        }
                        guard let delta = choice["delta"] as? [String: Any] else { continue }
                        if let content = delta["content"] as? String {
                            continuation.yield(content)
                        }
                        if let toolCalls = delta["tool_calls"] as? [[String: Any]] {
                            for tc in toolCalls {
                                guard let idx = tc["index"] as? Int else { continue }
                                let name = (tc["function"] as? [String: Any])?["name"] as? String ?? toolArgs[idx]?.name ?? ""
                                let args = (tc["function"] as? [String: Any])?["arguments"] as? String ?? ""
                                toolArgs[idx] = (name: name, args: (toolArgs[idx]?.args ?? "") + args)
                            }
                        }
                    }
                    if finishReason == "tool_calls" { break }
                }

                if finishReason == "tool_calls" {
                    for (_, tc) in toolArgs.sorted(by: { $0.key < $1.key }) {
                        guard let data = tc.args.data(using: .utf8),
                              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                        if tc.name == "checkbox_list", let items = json["items"] as? [[String: Any]] {
                            for item in items {
                                let label = item["label"] as? String ?? ""
                                let checked = item["checked"] as? Bool ?? false
                                continuation.yield(checked ? "[x] \(label)\n" : "[ ] \(label)\n")
                            }
                        }
                        if tc.name == "quick_buttons", let labels = json["labels"] as? [String] {
                            continuation.yield(labels.map { "[\($0)]" }.joined(separator: " "))
                        }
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
