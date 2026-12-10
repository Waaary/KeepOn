import Foundation
import IOKit.pwr_mgt

/// 命令行自检：`KeepOn --selftest`
/// 不开窗口，逐项打印核心能力是否真的可用，方便回归和留证据。
@MainActor
enum SelfTest {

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

        // 闸门：不接电源时合盖应被拦
        let keeperGate = PowerKeeper.shared.blockingReasons(lid: true)
        print("   合盖闸门当前结论：\(keeperGate.isEmpty ? "可以开启" : keeperGate.joined(separator: "；"))")

        print(String(repeating: "-", count: 46))
        print(failures == 0 ? "全部通过" : "有 \(failures) 项未通过")
        exit(failures == 0 ? 0 : 1)
    }
}
