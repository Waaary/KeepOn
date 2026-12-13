import Foundation
import Combine

/// 规则里盯着的某个 App：它一启动就自动保活，退出就放开。
struct WatchedApp: Codable, Identifiable, Equatable {
    var bundleID: String
    var name: String
    var enabled: Bool = true

    var id: String { bundleID }
}

/// 用户偏好。全部落在 UserDefaults，键名集中在这里，避免散落。
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    @Published var selectedTab = 0
    @Published private(set) var launchAtLogin = LoginItem.isEnabled()
    @Published private(set) var loginChangeFailed = false

    func setLaunchAtLogin(_ enabled: Bool) {
        guard !isolated else { launchAtLogin = enabled; return }
        let success = enabled ? LoginItem.enable() : LoginItem.disable()
        launchAtLogin = LoginItem.isEnabled()
        loginChangeFailed = !success || launchAtLogin != enabled
    }

    private enum Key {
        static let defaultSeconds = "defaultSeconds"
        static let legacyMaxHours = "maxHours"
        static let minBattery = "minBattery"
        static let requireAC = "requireAC"
        static let autoStart = "autoStart"
        static let autoLid = "autoLid"
        static let graceMinutes = "graceMinutes"
        static let lidModeDefault = "lidModeDefault"
        static let lockOnLid = "lockOnLid"
        static let watchedApps = "watchedApps"
        static let appWatchLid = "appWatchLid"
        static let preventDisplaySleep = "preventDisplaySleep"
        static let downloadWatch = "downloadWatch"
        static let schema = "keepon.schema"
    }

    /// 默认的本次保活时长（秒）。0 表示不限制。
    /// 面板上可以针对单次运行临时改，不写回这里。
    @Published var defaultSeconds: Int { didSet { save(defaultSeconds, Key.defaultSeconds) } }
    @Published var minBattery: Double { didSet { save(minBattery, Key.minBattery) } }
    @Published var requireAC: Bool { didSet { save(requireAC, Key.requireAC) } }
    @Published var autoStart: Bool { didSet { save(autoStart, Key.autoStart) } }
    @Published var autoLid: Bool { didSet { save(autoLid, Key.autoLid) } }
    @Published var graceMinutes: Double { didSet { save(graceMinutes, Key.graceMinutes) } }
    @Published var lidModeDefault: Bool { didSet { save(lidModeDefault, Key.lidModeDefault) } }
    /// 合盖后是否锁定屏幕（默认锁）
    @Published var lockOnLid: Bool { didSet { save(lockOnLid, Key.lockOnLid) } }
    /// 按 App 触发时是否直接进合盖保活
    @Published var appWatchLid: Bool { didSet { save(appWatchLid, Key.appWatchLid) } }
    /// 盯哪些 App
    @Published var watchedApps: [WatchedApp] { didSet { saveWatched() } }
    /// 是否顺手拦住显示器睡眠（默认关：允许熄屏，省电且不烧屏）
    @Published var preventDisplaySleep: Bool { didSet { save(preventDisplaySleep, Key.preventDisplaySleep) } }
    /// 下载文件时自动保活
    @Published var downloadWatch: Bool { didSet { save(downloadWatch, Key.downloadWatch) } }

    var hasTimeLimit: Bool { defaultSeconds > 0 }

    private let defaults: UserDefaults
    private let isolated: Bool

    private init() {
        isolated = CommandLine.arguments.contains { $0 == "--selftest" || $0.hasPrefix("--preview") || $0 == "--demo" }
        defaults = isolated ? UserDefaults(suiteName: "KeepOn.test.\(UUID().uuidString)")! : .standard
        defaults.register(defaults: [
            Key.defaultSeconds: 0,
            Key.minBattery: 20.0,
            Key.requireAC: false,
            Key.autoStart: false,
            Key.autoLid: true,
            Key.graceMinutes: 10.0,
            Key.lidModeDefault: true,
            Key.lockOnLid: true,
            Key.appWatchLid: true,
            Key.preventDisplaySleep: false,
            Key.downloadWatch: false
        ])
        defaultSeconds = defaults.integer(forKey: Key.defaultSeconds)
        minBattery = defaults.double(forKey: Key.minBattery)
        requireAC = defaults.bool(forKey: Key.requireAC)
        autoStart = defaults.bool(forKey: Key.autoStart)
        autoLid = defaults.bool(forKey: Key.autoLid)
        graceMinutes = defaults.double(forKey: Key.graceMinutes)
        lidModeDefault = defaults.bool(forKey: Key.lidModeDefault)
        lockOnLid = defaults.bool(forKey: Key.lockOnLid)
        appWatchLid = defaults.bool(forKey: Key.appWatchLid)
        watchedApps = Self.loadWatched(defaults)
        preventDisplaySleep = defaults.bool(forKey: Key.preventDisplaySleep)
        downloadWatch = defaults.bool(forKey: Key.downloadWatch)

        if !isolated { migrateIfNeeded() }
    }

    /// v1 默认 4 小时；v2 起默认不限制；v3 改用秒，并且支持按 App 触发。
    private func migrateIfNeeded() {
        let version = defaults.integer(forKey: Key.schema)
        guard version < 3 else { return }

        if version < 2, abs(defaults.double(forKey: Key.legacyMaxHours) - 4.0) < 0.001 {
            defaultSeconds = 0
        } else if version < 3, defaults.object(forKey: Key.legacyMaxHours) != nil {
            // 老配置里的「小时」换算成秒；面板默认值仍是「不限」
            let hours = defaults.double(forKey: Key.legacyMaxHours)
            defaultSeconds = hours > 0 ? Int((hours * 3600).rounded()) : 0
        }
        defaults.removeObject(forKey: Key.legacyMaxHours)
        defaults.set(3, forKey: Key.schema)
    }

    private func save(_ value: Any, _ key: String) {
        guard !isolated else { return }
        defaults.set(value, forKey: key)
    }

    private func saveWatched() {
        guard !isolated else { return }
        guard let data = try? JSONEncoder().encode(watchedApps) else { return }
        defaults.set(data, forKey: Key.watchedApps)
    }

    private static func loadWatched(_ defaults: UserDefaults) -> [WatchedApp] {
        guard let data = defaults.data(forKey: Key.watchedApps),
              let list = try? JSONDecoder().decode([WatchedApp].self, from: data)
        else { return [] }
        return list
    }

    // MARK: - 规则增删

    func isWatched(_ bundleID: String) -> Bool {
        watchedApps.contains { $0.bundleID == bundleID }
    }

    /// 加进规则；已经在里面就只更新名字，不重复加
    func addWatched(bundleID: String, name: String) {
        if let index = watchedApps.firstIndex(where: { $0.bundleID == bundleID }) {
            watchedApps[index].name = name
            watchedApps[index].enabled = true
        } else {
            watchedApps.append(WatchedApp(bundleID: bundleID, name: name, enabled: true))
        }
    }

    func removeWatched(bundleID: String) {
        watchedApps.removeAll { $0.bundleID == bundleID }
    }

    func toggleWatched(bundleID: String) {
        guard let index = watchedApps.firstIndex(where: { $0.bundleID == bundleID }) else { return }
        watchedApps[index].enabled.toggle()
    }

    // MARK: - 文案

    /// 0 表示不限
    static func durationText(_ seconds: Int) -> String {
        guard seconds > 0 else { return "不限" }
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        var parts: [String] = []
        if h > 0 { parts.append("\(h) 小时") }
        if m > 0 { parts.append("\(m) 分") }
        if s > 0 { parts.append("\(s) 秒") }
        return parts.joined(separator: " ")
    }
}
