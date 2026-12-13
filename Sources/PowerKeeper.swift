import Foundation
import Combine
import IOKit.pwr_mgt
import AppKit

/// 核心状态机：什么时候持锁、什么时候必须放开。
@MainActor
final class PowerKeeper: ObservableObject {

    enum Mode: String {
        case idle
        case lid

        var title: String {
            switch self {
            case .idle: return "仅防空闲睡眠"
            case .lid: return "合盖保活"
            }
        }
    }

    enum Origin: String {
        case manual
        case auto
        /// 由「按 App 保活」规则触发
        case app
        /// 由「下载时保活」触发
        case download
    }

    // MARK: - 对外状态

    @Published private(set) var isActive = false
    @Published private(set) var mode: Mode = .idle
    @Published private(set) var origin: Origin = .manual
    @Published private(set) var startedAt: Date?
    @Published private(set) var now = Date()

    @Published private(set) var battery = BatterySnapshot()
    @Published private(set) var thermal = "正常"
    @Published private(set) var lowPower = false
    @Published private(set) var lidClosed = false
    @Published private(set) var hasLid = true
    @Published private(set) var systemSleepDisabled = false
    @Published private(set) var privilegeGranted = false

    @Published private(set) var lastSleep: Date?
    @Published private(set) var bootDate = SystemProbe.bootDate()
    @Published private(set) var wasInterrupted = false
    @Published private(set) var preventers: [String] = []
    @Published private(set) var sessions: [AgentBridge.Session] = []
    /// 本次合盖后是否已经执行过「息屏 + 锁屏」
    @Published private(set) var privacyMode = false
    /// 本次保活选的时长（秒）；0 表示不限
    @Published private(set) var sessionSeconds = 0
    /// 本次到点时间；nil 表示不限
    @Published private(set) var deadline: Date?
    /// 规则里那些正在运行的 App 名字（按 App 保活用）
    @Published private(set) var triggeredApps: [String] = []
    /// 「下载时保活」是否正在生效
    @Published private(set) var downloading = false
    /// 当前下行速度，给面板显示用（字节/秒）
    @Published private(set) var downloadSpeed: Double = 0

    @Published var banner: String?
    @Published private(set) var pausedRules: Set<Origin> = []

    private let settings = AppSettings.shared
    private var assertionID: IOPMAssertionID = 0
    private var displayAssertionID: IOPMAssertionID = 0
    private var lidEngaged = false
    private var timer: Timer?
    private var tick = 0
    private var lastLidClosed = false

    // 下载探测：两秒一次采样，连续两拍超过阈值算「在下载」，掉速后宽限 20 秒收工
    private var network = DownloadDetector()

    // MARK: - 生命周期

    static let shared = PowerKeeper()

    init() {
        // pmset -g log 有 4MB 左右，只在启动/手动刷新时解析一次，之后靠系统通知实时更新
        lastSleep = SystemProbe.lastSleepDate()
        refreshAll()
        startTimer()
        observeSleepEvents()
        observeAppEvents()
    }

    private func startTimer() {
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.onTick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// 手动推一拍（自检用：命令行模式下没有 run loop，定时器不会自己走）
    func pump() { onTick() }

    private func onTick() {
        now = Date()
        tick += 1

        pollLid()

        if tick % 5 == 0 { refreshBattery() }
        else if isActive && (mode == .lid || settings.requireAC) { battery = SystemProbe.battery() }
        if tick % 20 == 0 { refreshThermal() }
        if tick % 60 == 0 { refreshSlow() }
        if isActive { enforceGuards() }

        evaluateAutoStart()
        if tick % 3 == 0 { evaluateAppWatch() }
        let needsReset = network.hasSample || downloading || origin == .download || pausedRules.contains(.download)
        if settings.downloadWatch ? tick % 2 == 0 : needsReset {
            sampleNetwork()
        }
        applyDisplayPolicy()
    }

    func refreshAll() {
        refreshBattery()
        refreshThermal()
        hasLid = SystemProbe.hasLid()
        lidClosed = SystemProbe.isLidClosed()
        refreshSlow()
    }

    private func refreshBattery() {
        battery = SystemProbe.battery()
        lidClosed = SystemProbe.isLidClosed()
        systemSleepDisabled = SystemProbe.isSystemSleepDisabled()
    }

    private func refreshThermal() {
        thermal = SystemProbe.thermalLabel()
        lowPower = SystemProbe.isLowPowerMode()
    }

    private func refreshSlow() {
        bootDate = SystemProbe.bootDate()
        sessions = AgentBridge.activeSessions(graceMinutes: settings.graceMinutes)
        preventers = SystemProbe.sleepPreventers()
        privilegeGranted = Privilege.isGranted()
        if let startedAt, let lastSleep, lastSleep > startedAt {
            wasInterrupted = true
        }
    }

    // MARK: - 合盖

    private func pollLid() {
        guard hasLid else { return }
        let closed = SystemProbe.isLidClosed()
        guard closed != lastLidClosed else {
            lidClosed = closed
            return
        }
        lastLidClosed = closed
        lidClosed = closed
        if closed { handleLidClose() } else { handleLidOpen() }
    }

    private func handleLidClose() {
        guard isActive, mode == .lid else { return }
        enterPrivacyMode()
    }

    private func handleLidOpen() {
        guard privacyMode else { return }
        privacyMode = false
        banner = nil
        refreshAll()
    }

    /// 合盖后：先锁屏再关屏。锁屏失败也要把屏幕熄掉，别让内容亮在那儿。
    private func enterPrivacyMode() {
        privacyMode = true
        applyDisplayPolicy()
        var parts: [String] = []
        if settings.lockOnLid {
            if ScreenLock.lock() {
                parts.append("已锁定")
            } else {
                parts.append("锁屏没成功（检查「进入屏保后要求密码」）")
            }
        }
        parts.append(SystemProbe.displaySleep() ? "已请求熄屏" : "熄屏失败")
        banner = "合盖保活中：" + parts.joined(separator: "，") + "。"
    }

    // MARK: - 睡眠事件

    private func observeSleepEvents() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleWillSleep() }
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshAll() }
        }
    }

    private func handleWillSleep() {
        lastSleep = Date()
        now = Date()
        if isActive {
            wasInterrupted = true
            banner = "系统睡眠中断了本次保活。"
            NSSound.beep()
        }
    }

    // MARK: - 按 App 保活

    private func observeAppEvents() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.evaluateAppWatch() }
            }
        }
    }

    /// 规则里启用的 App 有在跑就自动开始；都退出了就放开。
    func evaluateAppWatch() {
        let enabled = settings.watchedApps.filter { $0.enabled }
        let running = enabled.filter { AppWatcher.isRunning($0.bundleID) }
        let names = running.map(\.name)
        if names != triggeredApps { triggeredApps = names }
        if running.isEmpty && pausedRules.contains(.app) { pausedRules.remove(.app) }

        if isActive {
            // 只管自己触发的那次；手动开的、Agent 触发的都不动
            if origin == .app && running.isEmpty {
                stop(reason: "按 APP 保活已结束", pauseRules: false)
            }
            return
        }
        guard !running.isEmpty, !pausedRules.contains(.app) else { return }
        start(lid: hasLid && settings.appWatchLid, origin: .app)
    }

    // MARK: - 开关

    /// 开始、切换模式与运行中共用同一规则。接电偏好只约束普通保活。
    static func powerBlock(_ battery: BatterySnapshot, lid: Bool, minimum: Int, requireAC: Bool) -> String? {
        guard !battery.isOnAC else { return nil }
        if battery.percentage < minimum { return "电量低于 \(minimum)%，请接入电源" }
        if !lid && requireAC { return "普通保活已设为仅在接入电源时运行" }
        return nil
    }

    private func powerBlock(lid: Bool) -> String? {
        Self.powerBlock(battery, lid: lid, minimum: Int(settings.minBattery), requireAC: settings.requireAC)
    }

    /// 返回不能开启的原因；空数组表示可以开
    func blockingReasons(lid: Bool) -> [String] {
        var reasons: [String] = []
        if lid {
            if !hasLid { reasons.append("此 Mac 不支持合盖保活") }
            if !privilegeGranted { reasons.append("还没有完成一次性授权") }
        }
        if let reason = powerBlock(lid: lid) { reasons.append(reason) }
        if SystemProbe.isThermalCritical() {
            reasons.append("机身温度压力为\(thermal)，需要先降温")
        }
        return reasons
    }

    /// - Parameter seconds: 本次保活时长，0 表示不限。不传就用设置里的默认值。
    @discardableResult
    func start(lid: Bool, origin: Origin = .manual, seconds: Int? = nil) -> Bool {
        guard !isActive else { return true }
        battery = SystemProbe.battery()
        refreshThermal()
        let reasons = blockingReasons(lid: lid)
        guard reasons.isEmpty else {
            banner = reasons.joined(separator: "；")
            return false
        }

        createAssertion()
        guard assertionID != 0 else {
            banner = "系统拒绝创建防休眠断言。"
            return false
        }

        if lid && !enableLid() {
            releaseAssertion()
            return false
        }

        resetClock(seconds ?? settings.defaultSeconds)
        mode = lid ? .lid : .idle
        self.origin = origin
        isActive = true
        wasInterrupted = false
        banner = nil
        lastLidClosed = SystemProbe.isLidClosed()
        lidClosed = lastLidClosed
        refreshSlow()
        if lid && lastLidClosed { enterPrivacyMode() }
        applyDisplayPolicy()
        return true
    }

    private func resetClock(_ seconds: Int) {
        now = Date()
        startedAt = now
        sessionSeconds = max(0, seconds)
        deadline = sessionSeconds > 0 ? now.addingTimeInterval(TimeInterval(sessionSeconds)) : nil
    }

    private func enableLid() -> Bool {
        systemSleepDisabled = SystemProbe.isSystemSleepDisabled()
        if systemSleepDisabled { return true }
        guard Privilege.setSystemSleepDisabled(true) else {
            banner = "无法开启合盖保活，请在设置中检查授权。"
            return false
        }
        lidEngaged = true
        systemSleepDisabled = SystemProbe.isSystemSleepDisabled()
        guard systemSleepDisabled else {
            if restoreSleep() { banner = "未能确认合盖保活已开启，请检查系统睡眠设置。" }
            return false
        }
        return true
    }

    @discardableResult
    func restoreSleep() -> Bool {
        guard mode != .lid else { return false }
        let restored = Privilege.setSystemSleepDisabled(false)
        systemSleepDisabled = SystemProbe.isSystemSleepDisabled()
        guard restored && !systemSleepDisabled else {
            banner = "系统睡眠未恢复，请在「设置 → 授权」中重试。"
            return false
        }
        lidEngaged = false
        banner = nil
        return true
    }

    func changeLidMode(_ enabled: Bool) {
        guard isActive, enabled != (mode == .lid) else { return }
        if enabled {
            battery = SystemProbe.battery()
            let reasons = blockingReasons(lid: true)
            guard reasons.isEmpty else { banner = reasons.joined(separator: "；"); return }
            guard enableLid() else { return }
            mode = .lid
            banner = nil
            if SystemProbe.isLidClosed() { enterPrivacyMode() }
        } else {
            mode = .idle
            privacyMode = false
            if lidEngaged && !restoreSleep() { mode = .lid }
        }
        applyDisplayPolicy()
    }

    /// 点一下档位就直接开；已经在跑就按新时长重开，模式保持不变。
    func startPreset(_ seconds: Int, lid: Bool) {
        if isActive {
            resetClock(seconds)
            origin = .manual
        } else {
            start(lid: lid, seconds: seconds)
        }
    }

    func stop(reason: String? = nil, pauseRules: Bool = true) {
        guard isActive else { return }
        if pauseRules {
            // 手动结束或到期后，等本轮触发条件消失再接受新任务。
            if settings.watchedApps.contains(where: { $0.enabled && AppWatcher.isRunning($0.bundleID) }) { pausedRules.insert(.app) }
            if settings.autoStart && !AgentBridge.activeSessions(graceMinutes: settings.graceMinutes).isEmpty { pausedRules.insert(.auto) }
            if downloading { pausedRules.insert(.download) }
        }

        releaseAssertion()
        isActive = false
        mode = .idle
        origin = .manual
        startedAt = nil
        sessionSeconds = 0
        deadline = nil
        privacyMode = false
        if !lidEngaged || restoreSleep() { banner = reason }
        refreshAll()
    }

    /// 退出前调用，保证不留下持锁状态
    func shutdown() {
        if isActive { stop(reason: "App 退出", pauseRules: false) }
        if lidEngaged { restoreSleep() }
        if assertionID != 0 { releaseAssertion() }
        timer?.invalidate()
        timer = nil
    }

    // MARK: - 断言

    private func createAssertion() {
        var id: IOPMAssertionID = 0
        // 断言名走 ASCII：带中文时 pmset 会显示成空字符串
        let name = "KeepOn - Agent task running" as CFString
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            name,
            &id
        )
        assertionID = (result == kIOReturnSuccess) ? id : 0
    }

    private func releaseAssertion() {
        if displayAssertionID != 0 {
            IOPMAssertionRelease(displayAssertionID)
            displayAssertionID = 0
        }
        guard assertionID != 0 else { return }
        IOPMAssertionRelease(assertionID)
        assertionID = 0
    }

    // MARK: - 下载时保活

    /// 只认「持续的下行流量」。这是采样近似：局域网拷贝、云盘同步也会被算进来，
    /// 但它跟 Amphetamine 的判法一致，也比真去挂系统下载 API 稳。
    private func sampleNetwork() {
        if settings.downloadWatch {
            network.sample(SystemProbe.networkBytes()?.inbound, at: now)
        } else {
            network = DownloadDetector()
        }
        downloadSpeed = network.speed
        downloading = network.active
        if !downloading {
            pausedRules.remove(.download)
            if origin == .download { stop(reason: "下载保活已结束", pauseRules: false) }
        } else if !isActive && network.fastSamples >= 2 && !pausedRules.contains(.download) {
            start(lid: hasLid && settings.lidModeDefault, origin: .download)
        }
    }

    // MARK: - 显示器策略

    /// 显示器常亮仅在保活期间且开盖时生效。
    private func applyDisplayPolicy() {
        let want = isActive && !lidClosed && !privacyMode && settings.preventDisplaySleep
        if want && displayAssertionID == 0 {
            var id: IOPMAssertionID = 0
            let name = "KeepOn - keep display awake" as CFString
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                name,
                &id
            )
            displayAssertionID = (result == kIOReturnSuccess) ? id : 0
        } else if !want && displayAssertionID != 0 {
            IOPMAssertionRelease(displayAssertionID)
            displayAssertionID = 0
        }
    }

    // MARK: - 闸门

    private func enforceGuards() {
        if let deadline, now >= deadline {
            stop(reason: "本次 \(AppSettings.durationText(sessionSeconds)) 已到点")
            NSSound.beep()
            return
        }

        if let reason = powerBlock(lid: mode == .lid) {
            stop(reason: reason)
            NSSound.beep()
            return
        }

        if SystemProbe.isThermalCritical() {
            stop(reason: "机身温度压力为\(thermal)")
            NSSound.beep()
            return
        }

    }

    private func evaluateAutoStart() {
        let active = settings.autoStart ? AgentBridge.activeSessions(graceMinutes: settings.graceMinutes) : []
        if active != sessions { sessions = active }
        if active.isEmpty && pausedRules.contains(.auto) { pausedRules.remove(.auto) }
        if isActive {
            if origin == .auto && active.isEmpty {
                stop(reason: "Agent 保活已结束", pauseRules: false)
            }
            return
        }
        guard !active.isEmpty, !pausedRules.contains(.auto) else { return }
        start(lid: hasLid && settings.autoLid, origin: .auto)
    }

    // MARK: - 展示用

    var elapsed: TimeInterval {
        guard let startedAt else { return 0 }
        return max(0, now.timeIntervalSince(startedAt))
    }

    var elapsedText: String { Self.clock(elapsed) }

    /// 本次还剩多久；不限时返回 nil
    var remaining: TimeInterval? {
        guard let deadline else { return nil }
        return max(0, deadline.timeIntervalSince(now))
    }

    var remainingText: String? {
        guard let remaining else { return nil }
        return Self.clock(remaining.rounded(.up))
    }

    var sinceLastSleepText: String {
        guard let lastSleep else { return "暂无记录" }
        return Self.duration(now.timeIntervalSince(lastSleep))
    }

    var uptimeText: String {
        Self.duration(now.timeIntervalSince(bootDate))
    }

    /// 本次保活的时长说明
    var limitText: String {
        AppSettings.durationText(sessionSeconds)
    }

    static func clock(_ interval: TimeInterval) -> String {
        let total = Int(interval)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    static func duration(_ interval: TimeInterval) -> String {
        let total = Int(interval)
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let minutes = (total % 3600) / 60
        if days > 0 { return "\(days) 天 \(hours) 小时" }
        if hours > 0 { return "\(hours) 小时 \(minutes) 分" }
        return "\(minutes) 分"
    }
}
