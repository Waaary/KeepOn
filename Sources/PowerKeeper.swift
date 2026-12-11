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

    @Published var banner: String?

    private let settings = AppSettings.shared
    private var assertionID: IOPMAssertionID = 0
    private var lidEngaged = false
    private var timer: Timer?
    private var tick = 0
    private var lastLidClosed = false

    // MARK: - 生命周期

    static let shared = PowerKeeper()

    init() {
        // pmset -g log 有 4MB 左右，只在启动/手动刷新时解析一次，之后靠系统通知实时更新
        lastSleep = SystemProbe.lastSleepDate() ?? SystemProbe.lastSleepDate()
        refreshAll()
        startTimer()
        observeSleepEvents()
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

    private func onTick() {
        now = Date()
        tick += 1

        pollLid()

        if tick % 5 == 0 { refreshBattery() }
        if tick % 20 == 0 { refreshThermal() }
        if tick % 60 == 0 { refreshSlow() }
        if isActive { enforceGuards() }

        if settings.autoStart { evaluateAutoStart() }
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

    @discardableResult
    func start(lid: Bool, origin: Origin = .manual) -> Bool {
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

        startedAt = Date()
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
        guard assertionID != 0 else { return }
        IOPMAssertionRelease(assertionID)
        assertionID = 0
    }

    // MARK: - 闸门

    private func enforceGuards() {
        guard let startedAt else { return }
        let elapsed = now.timeIntervalSince(startedAt)

        if settings.hasTimeLimit && elapsed >= settings.maxHours * 3600 {
            stop(reason: "已到 \(Self.hoursText(settings.maxHours)) 上限")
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

    var sinceLastSleepText: String {
        guard let lastSleep else { return "暂无记录" }
        return Self.duration(now.timeIntervalSince(lastSleep))
    }

    var uptimeText: String {
        Self.duration(now.timeIntervalSince(bootDate))
    }

    var limitText: String {
        settings.hasTimeLimit ? Self.hoursText(settings.maxHours) : "不限"
    }

    static func hoursText(_ hours: Double) -> String {
        if hours == hours.rounded() { return "\(Int(hours)) 小时" }
        return String(format: "%.1f 小时", hours)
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
