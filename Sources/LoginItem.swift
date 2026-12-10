import Foundation

/// 开机自启：用 LaunchAgent 实现。ad-hoc 签名的 App 走 SMAppService 容易在未公证时报错，
/// 直接往 ~/Library/LaunchAgents 放一个 plist 更稳，也方便用户自己检查/删除。
enum LoginItem {

    static let label = "com.waaary.keepon"

    static var plistURL: URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static func isEnabled() -> Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    @discardableResult
    static func enable() -> Bool {
        let executable = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/KeepOn").path
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [executable],
            "RunAtLoad": true,
            "KeepAlive": false,
            "ProcessType": "Interactive"
        ]
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try FileManager.default.createDirectory(
                at: plistURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: plistURL)
        } catch {
            return false
        }
        reload()
        return true
    }

    @discardableResult
    static func disable() -> Bool {
        var result = true
        if FileManager.default.fileExists(atPath: plistURL.path) {
            do { try FileManager.default.removeItem(at: plistURL) } catch { result = false }
        }
        _ = SystemProbe.run("/bin/launchctl", ["bootout", "gui/\(getuid())/\(label)"])
        return result
    }

    private static func reload() {
        _ = SystemProbe.run("/bin/launchctl", ["bootout", "gui/\(getuid())/\(label)"])
        _ = SystemProbe.run("/bin/launchctl", ["bootstrap", "gui/\(getuid())", plistURL.path])
    }
}
