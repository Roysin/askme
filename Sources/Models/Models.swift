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
    var openclawToken: String
    var hermesToken: String
    var openclawModel: String
    var hermesModel: String
    var panelX: Double?
    var panelY: Double?

    static let `default` = AIConfig(
        openclawBaseURL: "http://127.0.0.1:18789/v1",
        hermesBaseURL: "http://127.0.0.1:8642/v1",
        openclawToken: "5d1728f80e27ea2e0ed02631f00f4187aecae849385b1f7e",
        hermesToken: "71622d95b9afdf64576661631ce8969d783ef044ad10735fd45e847382ef3fb8",
        openclawModel: "openclaw/default",
        hermesModel: "hermes-agent",
        panelX: nil,
        panelY: nil
    )
}
