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

    private let settings = AppSettings.shared
    private var assertionID: IOPMAssertionID = 0
    private var displayAssertionID: IOPMAssertionID = 0
    private var lidEngaged = false
    private var timer: Timer?
    private var tick = 0
    private var lastLidClosed = false

    // 下载探测：两秒一次采样，连续两拍超过阈值算「在下载」，掉速后宽限 20 秒收工
    private var lastNetSample: (bytes: UInt64, at: Date)?
    private var fastSamples = 0
    private var slowSamples = 0
    private static let downloadThreshold: Double = 400 * 1024

    // MARK: - 生命周期

    static let shared = PowerKeeper()

    init() {
        // pmset -g log 有 4MB 左右，只在启动/手动刷新时解析一次，之后靠系统通知实时更新
        lastSleep = SystemProbe.lastSleepDate() ?? SystemProbe.lastSleepDate()
        refreshAll()
        startTimer()
        observeSleepEvents()
        observeAppEvents()
        if systemSleepDisabled && !isActive {
            banner = "系统休眠开关处于关闭状态，如果这不是你手动设置的，可以在设置里恢复。"
        }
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
        if tick % 20 == 0 { refreshThermal() }
        if tick % 60 == 0 { refreshSlow() }
        if isActive { enforceGuards() }

        if settings.autoStart { evaluateAutoStart() }
        if tick % 3 == 0 { evaluateAppWatch() }
        if tick % 2 == 0 { sampleNetwork() }
        applyDisplayPolicy()
    }

    func refreshAll() {
        refreshBattery()
        refreshThermal()
        hasLid = SystemProbe.hasLid()
        lidClosed = SystemProbe.isLidClosed()
        systemSleepDisabled = SystemProbe.isSystemSleepDisabled()
        privilegeGranted = Privilege.isGranted()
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
        banner = "已开盖：屏幕亮起，需要密码解锁后才回到桌面。"
        refreshAll()
    }

    /// 合盖后：先锁屏再关屏。锁屏失败也要把屏幕熄掉，别让内容亮在那儿。
    private func enterPrivacyMode() {
        var parts: [String] = []
        if settings.lockOnLid {
            if ScreenLock.lock() {
                parts.append("已锁定")
            } else {
                parts.append("锁屏没成功（检查「进入屏保后要求密码」）")
            }
        }
        SystemProbe.displaySleep()
        parts.append("屏幕已关闭")
        privacyMode = true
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
            banner = "系统刚刚睡了一觉，保活没有拦住它。"
        }
        NSSound.beep()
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

        if isActive {
            // 只管自己触发的那次；手动开的、Agent 触发的都不动
            if origin == .app && running.isEmpty {
                stop(reason: "指定的 App 都已退出")
            }
            return
        }
        guard !running.isEmpty else { return }
        start(lid: settings.appWatchLid && privilegeGranted, origin: .app)
    }

    // MARK: - 开关

    /// 返回不能开启的原因；空数组表示可以开
    func blockingReasons(lid: Bool) -> [String] {
        var reasons: [String] = []
        if lid {
            if !hasLid { reasons.append("这台机器没有屏幕盖") }
            if !battery.isOnAC { reasons.append("合盖保活必须接电源") }
            if battery.percentage < Int(settings.minBattery) {
                reasons.append("电量 \(battery.percentage)% 低于下限 \(Int(settings.minBattery))%")
            }
            if !privilegeGranted { reasons.append("还没有完成一次性授权") }
        } else if settings.requireAC && !battery.isOnAC && battery.percentage < Int(settings.minBattery) {
            reasons.append("电量 \(battery.percentage)% 低于下限且未接电源")
        }
        if SystemProbe.isThermalCritical() {
            reasons.append("机身温度压力为\(thermal)，需要先降温")
        }
        return reasons
    }

    /// - Parameter seconds: 本次保活时长，0 表示不限。不传就用设置里的默认值。
    @discardableResult
    func start(lid: Bool, origin: Origin = .manual, seconds: Int? = nil) -> Bool {
        guard !isActive else { return true }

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

        var finalMode: Mode = .idle
        if lid {
            if Privilege.setSystemSleepDisabled(true) {
                lidEngaged = true
                finalMode = .lid
            } else {
                banner = "系统休眠开关写入失败，已退化为仅防空闲睡眠。"
            }
        }

        let limit = max(0, seconds ?? settings.defaultSeconds)
        startedAt = Date()
        sessionSeconds = limit
        deadline = limit > 0 ? startedAt!.addingTimeInterval(TimeInterval(limit)) : nil
        mode = finalMode
        self.origin = origin
        isActive = true
        wasInterrupted = false
        banner = nil
        lastLidClosed = SystemProbe.isLidClosed()
        lidClosed = lastLidClosed
        refreshSlow()
        if finalMode == .lid && lastLidClosed { enterPrivacyMode() }
        return true
    }

    /// 点一下档位就直接开；已经在跑就按新时长重开，模式保持不变。
    func startPreset(_ seconds: Int, lid: Bool) {
        if isActive {
            let keepLid = mode == .lid
            stop(reason: "换成新时长")
            start(lid: keepLid, seconds: seconds)
        } else {
            start(lid: lid, seconds: seconds)
        }
    }

    func stop(reason: String = "手动关闭") {
        guard isActive else {
            // 没有会话但系统开关还开着，顺手复位
            if systemSleepDisabled && privilegeGranted {
                Privilege.setSystemSleepDisabled(false)
                systemSleepDisabled = SystemProbe.isSystemSleepDisabled()
            }
            return
        }

        releaseAssertion()

        if lidEngaged {
            Privilege.setSystemSleepDisabled(false)
            lidEngaged = false
        }

        isActive = false
        mode = .idle
        startedAt = nil
        sessionSeconds = 0
        deadline = nil
        privacyMode = false
        banner = "已关闭：\(reason)"
        refreshAll()
    }

    /// 退出前调用，保证不留下持锁状态
    func shutdown() {
        if isActive { stop(reason: "App 退出") }
        if lidEngaged || systemSleepDisabled {
            Privilege.setSystemSleepDisabled(false)
        }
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
        guard let nowBytes = SystemProbe.networkBytes() else { return }
        defer { lastNetSample = (nowBytes.inbound + nowBytes.outbound, now) }

        guard let last = lastNetSample else { return }
        let seconds = max(0.5, now.timeIntervalSince(last.at))
        let delta = Double(nowBytes.inbound + nowBytes.outbound - last.bytes)
        let speed = max(0, delta / seconds)
        downloadSpeed = speed

        guard settings.downloadWatch else {
            fastSamples = 0
            slowSamples = 0
            if downloading { downloading = false }
            return
        }

        if speed > Self.downloadThreshold {
            fastSamples += 1
            slowSamples = 0
        } else {
            fastSamples = 0
            slowSamples += 1
        }
        downloading = fastSamples >= 2

        if isActive {
            if origin == .download && slowSamples >= 10 {
                stop(reason: "下载已结束")
            }
        } else if fastSamples >= 2 {
            start(lid: settings.autoLid && privilegeGranted, origin: .download, seconds: 0)
        }
    }

    // MARK: - 显示器策略

    /// 「允许显示器睡眠」是默认行为；用户在设置里关掉它，就额外持一根显示器断言。
    private func applyDisplayPolicy() {
        let want = isActive && settings.preventDisplaySleep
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
        guard let startedAt else { return }
        _ = startedAt

        if let deadline, now >= deadline {
            stop(reason: "本次 \(AppSettings.durationText(sessionSeconds)) 已到点")
            NSSound.beep()
            return
        }

        if battery.percentage < Int(settings.minBattery) && !battery.isOnAC {
            stop(reason: "电量低于 \(Int(settings.minBattery))%")
            NSSound.beep()
            return
        }

        if SystemProbe.isThermalCritical() {
            stop(reason: "机身温度压力为\(thermal)")
            NSSound.beep()
            return
        }

        if mode == .lid && !battery.isOnAC {
            stop(reason: "已断开电源，合盖保活关闭")
            NSSound.beep()
        }
    }

    private func evaluateAutoStart() {
        let active = AgentBridge.activeSessions(graceMinutes: settings.graceMinutes)
        if isActive {
            if origin == .auto && active.isEmpty {
                stop(reason: "Agent 已空闲")
            }
            return
        }
        guard !active.isEmpty else { return }
        let wantLid = settings.autoLid && privilegeGranted
        start(lid: wantLid, origin: .auto)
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
        return Self.clock(remaining)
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
