import Foundation

/// 与 Agent（Claude Code 等）的桥：hook 写文件，App 读文件判断「是否在干活」。
enum AgentBridge {

    struct Session: Identifiable, Equatable {
        let id: String
        let lastEvent: String
        let updatedAt: Date
    }

    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return base.appendingPathComponent("KeepOn/sessions", isDirectory: true)
    }

    static func ensureDirectory() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// 读取所有会话，按最近活动排序
    static func allSessions() -> [Session] {
        ensureDirectory()
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []

        var sessions: [Session] = []
        for url in urls where !url.hasDirectoryPath {
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            let date = values?.contentModificationDate ?? Date.distantPast
            let raw = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            let parts = raw.split(separator: " ").map(String.init)
            let event = parts.count > 1 ? parts[1] : "unknown"
            sessions.append(Session(id: url.lastPathComponent, lastEvent: event, updatedAt: date))
        }
        return sessions.sorted { $0.updatedAt > $1.updatedAt }
    }

    /// 有会话在宽限期内且最后一个事件不是 Stop，就算在干活
    static func activeSessions(graceMinutes: Double) -> [Session] {
        let deadline = Date().addingTimeInterval(-graceMinutes * 60)
        return allSessions().filter { session in
            guard session.updatedAt >= deadline else { return false }
            let event = session.lastEvent.lowercased()
            return event != "stop" && event != "sessionend"
        }
    }
}
