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

private func parseSSE(_ data: Data, yield: @Sendable (String) -> Void) -> Bool {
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

// MARK: - Interactive Content Prompt

private let interactivePrompt = """
You can use interactive formats in your responses:

- Checkboxes: `[x] task` for completed items, `[ ] task` for pending items. Display checkbox lists when presenting options or todo items.
- Quick buttons: `[label]` at the end of a response. Use for suggested follow-ups like `[详细解释]` `[代码示例]` `[简化]`.
- URLs: Plain URLs are automatically clickable.

Users can tap checkboxes to toggle them, and quick buttons to send the label as a message.
"""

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

        var msgs = session.messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        msgs.insert(["role": "system", "content": interactivePrompt], at: 0)
        let bodyDict: [String: Any] = [
            "model": config.openclawModel,
            "messages": msgs,
            "stream": true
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

        var msgs = session.messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        msgs.insert(["role": "system", "content": interactivePrompt], at: 0)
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
