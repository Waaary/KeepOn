import Foundation
import AppKit

/// 「按 App 保活」用到的探测：谁在跑、某个 App 是不是在跑、选中的 .app 是什么。
/// 只读，不做任何拉起或终止。
enum AppWatcher {

    struct Running: Identifiable {
        let bundleID: String
        let name: String
        let icon: NSImage?

        var id: String { bundleID }
    }

    /// 当前前台可见的 App（不含菜单栏小工具和本进程）
    @MainActor
    static func runningApps() -> [Running] {
        let mine = Bundle.main.bundleIdentifier
        var seen = Set<String>()
        var result: [Running] = []

        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy == .regular else { continue }
            guard let bundleID = app.bundleIdentifier, bundleID != mine else { continue }
            guard !seen.contains(bundleID) else { continue }
            seen.insert(bundleID)
            result.append(Running(
                bundleID: bundleID,
                name: app.localizedName ?? bundleID,
                icon: app.icon
            ))
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// 某个 App 现在是不是在跑
    @MainActor
    static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    struct Installed: Identifiable, Sendable {
        let id: String
        let name: String
        let url: URL
    }

    /// 在后台读取标准应用目录，不进入 .app 内部，也不启动应用。
    static func installedApps() -> [Installed] {
        let fm = FileManager.default
        let roots = fm.urls(for: .applicationDirectory, in: [.userDomainMask, .localDomainMask, .systemDomainMask])
        var apps: [Installed] = []
        var seen = Set<String>()
        for root in roots {
            guard let files = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in files {
                if Task.isCancelled { return [] }
                guard url.pathExtension.lowercased() == "app", let bundle = Bundle(url: url),
                      let id = bundle.bundleIdentifier, id != Bundle.main.bundleIdentifier,
                      bundle.object(forInfoDictionaryKey: "LSBackgroundOnly") as? Bool != true,
                      seen.insert(id).inserted else { continue }
                let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? fm.displayName(atPath: url.path)
                apps.append(Installed(id: id, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name, url: url))
            }
        }
        return apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// 从用户选中的 .app 读出 bundle id 和名字
    static func info(at url: URL) -> Running? {
        guard let bundle = Bundle(url: url), let bundleID = bundle.bundleIdentifier else { return nil }
        let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        return Running(bundleID: bundleID, name: name, icon: icon)
    }

    /// 已安装 App 的图标（规则列表里用，规则本身只存 bundle id 和名字）
    static func icon(for bundleID: String) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
