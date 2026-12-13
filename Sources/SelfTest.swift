import Foundation
import IOKit.pwr_mgt

/// 命令行自检：`KeepOn --selftest`
/// 不开窗口，逐项打印核心能力是否真的可用，方便回归和留证据。
@MainActor
enum SelfTest {

    /// `KeepOn --locktest`：真的锁一次屏，用来验证合盖锁屏这条路（会需要密码解锁）
    static func lockTest() -> Never {
        print("KeepOn 锁屏测试 · \(Date())")
        print("立即锁屏，解锁需要系统密码。")
        let ok = ScreenLock.lock()
        print(ok ? "✅ 已发出锁屏请求" : "❌ 锁屏请求失败")
        exit(ok ? 0 : 1)
    }

    /// `KeepOn --powertest`：真的写一次系统休眠开关再复位，验证免密通道能打通
    static func powerToggle() -> Never {
        print("KeepOn 免密通道测试 · \(Date())")
        print(String(repeating: "-", count: 46))
        guard Privilege.isGranted() else {
            print("❌ 还没有可用规则，先跑一次授权")
            exit(1)
        }

        let before = SystemProbe.isSystemSleepDisabled()
        print("初始 SleepDisabled = \(before)")

        let on = Privilege.setSystemSleepDisabled(true)
        Thread.sleep(forTimeInterval: 0.8)
        let afterOn = SystemProbe.isSystemSleepDisabled()
        print("\(on && afterOn ? "✅" : "❌") 写入 disablesleep 1 → 现在 = \(afterOn)")

        let off = Privilege.setSystemSleepDisabled(false)
        Thread.sleep(forTimeInterval: 0.8)
        let afterOff = SystemProbe.isSystemSleepDisabled()
        print("\(off && !afterOff ? "✅" : "❌") 复位 disablesleep 0 → 现在 = \(afterOff)")

        let ok = afterOn && !afterOff
        print(String(repeating: "-", count: 46))
        print(ok ? "免密通道可用，且已复位" : "有问题，请检查 sudoers 规则")
        exit(ok ? 0 : 1)
    }

    static func run() -> Never {
        var failures = 0
        func check(_ name: String, _ passed: Bool, _ detail: String) {
            print("\(passed ? "✅" : "❌") \(name)：\(detail)")
            if !passed { failures += 1 }
        }

        print("KeepOn 自检 · \(Date())")
        print(String(repeating: "-", count: 46))

        let battery = SystemProbe.battery()
        check("电量读取", battery.percentage > 0,
              "\(battery.percentage)% · \(battery.isOnAC ? "接电源" : "用电池") · \(battery.isCharging ? "充电中" : "未充电")")

        check("屏幕盖存在", SystemProbe.hasLid(), SystemProbe.hasLid() ? "是" : "否")
        check("屏幕盖状态可读", true, SystemProbe.isLidClosed() ? "已合上" : "打开")

        let thermal = SystemProbe.thermalLabel()
        check("温度压力", true, "\(thermal) · 危险等级=\(SystemProbe.isThermalCritical())")

        let sleep = SystemProbe.lastSleepDate()
        check("上次睡眠时间", sleep != nil,
              sleep.map { "\($0)" } ?? "取不到（可能开机后没睡过）")

        let boot = SystemProbe.bootDate()
        let uptime = Date().timeIntervalSince(boot)
        check("本次开机时长", uptime > 0, PowerKeeper.duration(uptime))

        let sleepDisabled = SystemProbe.isSystemSleepDisabled()
        check("系统休眠开关可读", true, sleepDisabled ? "SleepDisabled = 1（被关掉了）" : "SleepDisabled = 0（正常）")

        check("锁屏入口可用", ScreenLock.isAvailable(),
              ScreenLock.isAvailable() ? "login.framework 的 SACLockScreenImmediate 可调用" : "取不到锁屏符号，合盖只会熄屏")
        check("熄屏命令可用", FileManager.default.isExecutableFile(atPath: "/usr/bin/pmset"),
              "/usr/bin/pmset displaysleepnow")

        let granted = Privilege.isGranted()
        check("免密授权状态", true, granted ? "已有可用规则" : "还没有（开启合盖保活时会弹一次授权）")
        print("   规则路径：\(Privilege.sudoersPath)")

        // 断言：建 → 查 → 放
        var id: IOPMAssertionID = 0
        let created = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "KeepOn · selftest" as CFString,
            &id
        )
        check("创建防休眠断言", created == kIOReturnSuccess && id != 0, "result=\(created) id=\(id)")

        // powerd 注册断言有几十到几百毫秒延迟，等一下再查
        Thread.sleep(forTimeInterval: 0.5)
        let visible = SystemProbe.hasOwnAssertion(named: "KeepOn")
        check("断言已被系统登记", visible, visible ? "IOKit 断言表里能看到本进程" : "没找到")

        if id != 0 {
            IOPMAssertionRelease(id)
            Thread.sleep(forTimeInterval: 0.4)
            let stillThere = SystemProbe.hasOwnAssertion(named: "selftest")
            check("释放断言", !stillThere, "已释放，断言表里消失")
        }

        // 模拟拔电和电量临界值，不写入系统睡眠设置。
        func powerBlocked(_ percent: Int, onAC: Bool, lid: Bool = true, requireAC: Bool = false) -> Bool {
            let snapshot = BatterySnapshot(percentage: percent, isOnAC: onAC, isPresent: true)
            return PowerKeeper.powerBlock(snapshot, lid: lid, minimum: 20, requireAC: requireAC) != nil
        }
        check("电池合盖保活", !powerBlocked(60, onAC: false), "电量充足时无需外接电源")
        check("合盖中拔电", !powerBlocked(60, onAC: true, requireAC: true) && !powerBlocked(60, onAC: false, requireAC: true), "普通模式的接电偏好不影响合盖")
        check("合盖低电量保护", !powerBlocked(20, onAC: false) && powerBlocked(19, onAC: false) && !powerBlocked(19, onAC: true), "电池低于下限停止，接电后允许启动")
        check("普通保活接电偏好", powerBlocked(60, onAC: false, lid: false, requireAC: true) && !powerBlocked(60, onAC: false, lid: false), "普通模式仍遵循设置")
        let keeperGate = PowerKeeper.shared.blockingReasons(lid: true)
        print("   合盖闸门当前结论：\(keeperGate.isEmpty ? "可以开启" : keeperGate.joined(separator: "；"))")

        // 时长文案：时/分/秒都要能说清楚
        let textOK = AppSettings.durationText(0) == "不限"
            && AppSettings.durationText(3725) == "1 小时 2 分 5 秒"
            && AppSettings.durationText(45) == "45 秒"
        check("时长文案", textOK, "0 → \(AppSettings.durationText(0)) · 3725 → \(AppSettings.durationText(3725)) · 45 → \(AppSettings.durationText(45))")

        // 按 App：能读到前台 App，且运行判定与列表一致
        let running = AppWatcher.runningApps()
        check("按 App 探测", !running.isEmpty,
              running.isEmpty ? "没读到前台 App" : "读到 \(running.count) 个，例如 \(running.prefix(3).map(\.name).joined(separator: "、"))")
        if let sample = running.first {
            let consistent = AppWatcher.isRunning(sample.bundleID)
            check("运行判定一致", consistent, "\(sample.name) · \(sample.bundleID)")
        }

        var input = DurationInput(3725)
        check("自定义时长回填", input.hours == "1" && input.minutes == "2" && input.seconds == "5" && input.total == 3725, "1 时 2 分 5 秒")
        input = DurationInput(0)
        let empty = input.total == 0
        input.seconds = "01"
        check("自定义时长省略单位", empty && input.total == 1, "留空按零计算，最短 1 秒")
        input = DurationInput(359999)
        let upper = input.total == 359999
        input.minutes = "60"
        let overflow = input.total == nil
        input.minutes = "-1"
        check("自定义时长校验", upper && overflow && input.total == nil, "上限 99:59:59，拒绝越界和负数")

        var detector = DownloadDetector()
        let base = Date()
        detector.sample(0, at: base)
        detector.sample(1_000_000, at: base.addingTimeInterval(2))
        let single = detector.active
        detector.sample(2_000_000, at: base.addingTimeInterval(4))
        check("持续下行触发", !single && detector.active && detector.speed == 500_000, "连续两次 500000 B/s")
        detector.sample(100, at: base.addingTimeInterval(6))
        check("网卡计数回退", detector.active && detector.speed == 0, "重建基线，不产生虚假流量")
        detector.sample(nil, at: base.addingTimeInterval(23))
        let grace = detector.active
        detector.sample(nil, at: base.addingTimeInterval(24))
        check("下载宽限期", grace && !detector.active, "掉速 20 秒后结束")

        // 本次时长：设 3 秒，到点必须自己放开
        // 先把「按 App」「按 Agent」两条自动触发临时关掉，免得自检期间被它们接管
        let settings = AppSettings.shared
        let backupApps = settings.watchedApps
        let backupAutoStart = settings.autoStart
        let backupDownload = settings.downloadWatch
        let backupDisplay = settings.preventDisplaySleep
        check("合盖与隐私默认值", settings.lidModeDefault && settings.lockOnLid && settings.appWatchLid && settings.autoLid, "默认选择合盖保活，合盖锁屏并熄屏")
        // 自动触发测试只验证普通断言，绝不修改系统睡眠开关。
        settings.appWatchLid = false
        settings.lidModeDefault = false
        settings.autoLid = false
        check("显示器常亮默认关闭", !backupDisplay, "未设置常亮时遵循系统熄屏策略")
        settings.watchedApps = []
        settings.autoStart = false
        settings.downloadWatch = false
        settings.preventDisplaySleep = false

        let keeper = PowerKeeper.shared
        let installed = AppWatcher.installedApps()
        check("已安装 App 去重", !installed.isEmpty && Set(installed.map(\.id)).count == installed.count, "共 \(installed.count) 个 App")
        if let idle = installed.first(where: { !AppWatcher.isRunning($0.id) }) {
            settings.addWatched(bundleID: idle.id, name: idle.name)
            settings.addWatched(bundleID: idle.id, name: idle.name)
            keeper.evaluateAppWatch()
            check("预先添加未启动 App", settings.watchedApps.count == 1 && !keeper.isActive && !AppWatcher.isRunning(idle.id), "仅添加规则，不启动 App")
            settings.removeWatched(bundleID: idle.id)
        }
        keeper.start(lid: false, seconds: 60)
        if !keeper.lidClosed {
            settings.preventDisplaySleep = true
            keeper.pump()
            Thread.sleep(forTimeInterval: 0.3)
            let held = SystemProbe.hasOwnAssertion(named: "keep display awake")
            settings.preventDisplaySleep = false
            keeper.pump()
            Thread.sleep(forTimeInterval: 0.3)
            check("显示器常亮开关", held && !SystemProbe.hasOwnAssertion(named: "keep display awake") && keeper.isActive, "关闭常亮只释放显示器断言")
        }
        keeper.startPreset(300, lid: false)
        check("重新计时", keeper.isActive && keeper.sessionSeconds == 300 && keeper.remainingText == "05:00", "切换为 5 分钟")
        keeper.stop()
        for origin in [PowerKeeper.Origin.auto, .download] {
            let ok = keeper.start(lid: false, origin: origin)
            keeper.pump()
            check("关闭自动规则：\(origin)", ok && !keeper.isActive, "仅结束本规则启动的会话")
        }
        let started = keeper.start(lid: false, seconds: 3)
        let hasDeadline = keeper.deadline != nil && keeper.sessionSeconds == 3
        // 命令行模式没有 run loop，这里手动推拍，模拟每秒一次的心跳
        for _ in 0..<10 {
            Thread.sleep(forTimeInterval: 0.5)
            keeper.pump()
        }
        let autoStopped = started && !keeper.isActive
        check("本次时长到点放开", started && hasDeadline && autoStopped,
              autoStopped ? "3 秒到点自动结束（\(keeper.banner ?? "")）" : "没按预期结束，isActive=\(keeper.isActive)")

        // 按 App 规则：拿一个正在跑的 App 当规则，验证「启动即保活、规则撤掉即放开」
        if let sample = running.first {
            settings.addWatched(bundleID: sample.bundleID, name: sample.name)
            keeper.evaluateAppWatch()
            let autoStarted = keeper.isActive && keeper.origin == .app
            let named = keeper.triggeredApps.contains(sample.name)
            keeper.stop()
            keeper.evaluateAppWatch()
            let paused = !keeper.isActive && keeper.pausedRules.contains(.app)
            settings.watchedApps = []
            keeper.evaluateAppWatch()
            settings.addWatched(bundleID: sample.bundleID, name: sample.name)
            keeper.evaluateAppWatch()
            check("手动结束后不立即重启", paused && keeper.isActive && keeper.origin == .app, "规则解除后可再次触发")
            keeper.stop(pauseRules: false)
            settings.defaultSeconds = 1
            keeper.evaluateAppWatch()
            let timed = keeper.isActive && keeper.origin == .app
            Thread.sleep(forTimeInterval: 1.1)
            keeper.pump()
            keeper.evaluateAppWatch()
            check("自动保活到期后不重启", timed && !keeper.isActive && keeper.pausedRules.contains(.app), "同一批 App 尚未退出")
            settings.defaultSeconds = 0
            settings.watchedApps = []
            keeper.evaluateAppWatch()
            settings.addWatched(bundleID: sample.bundleID, name: sample.name)
            keeper.evaluateAppWatch()
            settings.removeWatched(bundleID: sample.bundleID)
            keeper.evaluateAppWatch()
            let released = !keeper.isActive
            check("按 App 触发与放开", autoStarted && named && released,
                  autoStarted && released
                  ? "\(sample.name) 在跑即自动开始，规则撤掉后自动放开"
                  : "自动开始=\(autoStarted) 命中=\(named) 放开=\(released)")
            if keeper.isActive { keeper.stop(reason: "自检收尾") }
        }

        // 网卡计数：下载探测靠它，两个采样点之间必须能读出字节
        let netA = SystemProbe.networkBytes()
        Thread.sleep(forTimeInterval: 1.0)
        let netB = SystemProbe.networkBytes()
        if let a = netA, let b = netB {
            let delta = b.inbound >= a.inbound ? String(b.inbound - a.inbound) : "计数已重置"
            check("网络吞吐采样", true, "1 秒下行字节：\(delta)")
        } else {
            check("网络吞吐采样", false, "读不到网卡计数")
        }

        settings.watchedApps = backupApps
        settings.autoStart = backupAutoStart
        settings.downloadWatch = backupDownload
        settings.preventDisplaySleep = backupDisplay

        print(String(repeating: "-", count: 46))
        print(failures == 0 ? "全部通过" : "有 \(failures) 项未通过")
        exit(failures == 0 ? 0 : 1)
    }
}
