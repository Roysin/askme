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
