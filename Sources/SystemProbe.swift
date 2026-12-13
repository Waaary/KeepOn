import Foundation
import IOKit
import IOKit.ps

struct BatterySnapshot {
    var percentage: Int = 100
    var isOnAC: Bool = true
    var isCharging: Bool = false
    var isPresent: Bool = false
}

/// 所有只读系统探测都放这里，避免 UI 层直接碰 IOKit。
enum SystemProbe {

    // MARK: - 电量

    static func battery() -> BatterySnapshot {
        var snapshot = BatterySnapshot()
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return snapshot }

        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?
                .takeUnretainedValue() as? [String: Any] else { continue }
            guard (desc[kIOPSIsPresentKey] as? Bool) ?? true else { continue }

            snapshot.isPresent = true
            let state = desc[kIOPSPowerSourceStateKey] as? String ?? ""
            snapshot.isOnAC = (state == kIOPSACPowerValue)
            snapshot.isCharging = (desc[kIOPSIsChargingKey] as? Bool) ?? false

            let current = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = desc[kIOPSMaxCapacityKey] as? Int ?? 100
            if max > 0 {
                snapshot.percentage = Int((Double(current) / Double(max) * 100).rounded())
            }
            break
        }
        return snapshot
    }

    // MARK: - 合盖

    private static func clamshellProperty() -> Bool? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let value = IORegistryEntryCreateCFProperty(
            service, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0
        )?.takeRetainedValue() as? Bool
        return value
    }

    /// 这台机器有没有盖子
    static func hasLid() -> Bool { clamshellProperty() != nil }

    static func isLidClosed() -> Bool { clamshellProperty() ?? false }

    // MARK: - 热压力与低电量模式

    static func thermalLabel() -> String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "正常"
        case .fair: return "偏高"
        case .serious: return "过高"
        case .critical: return "危险"
        @unknown default: return "未知"
        }
    }

    static func isThermalCritical() -> Bool {
        let state = ProcessInfo.processInfo.thermalState
        return state == .serious || state == .critical
    }

    static func isLowPowerMode() -> Bool {
        ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    // MARK: - pmset

    @discardableResult
    static func run(_ path: String, _ args: [String]) -> (status: Int32, output: String) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: path)
        task.arguments = args
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        do {
            try task.run()
        } catch {
            return (-1, "")
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return (task.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }

    /// 立刻熄屏。只关显示，进程和网络都还在跑。
    @discardableResult
    static func displaySleep() -> Bool {
        run("/usr/bin/pmset", ["displaysleepnow"]).status == 0
    }

    // MARK: - 网络吞吐（「下载时保活」用）

    /// 所有物理网卡的收发字节总数。用它做差分算速度，比每次 spawn 一个进程便宜。
    static func networkBytes() -> (inbound: UInt64, outbound: UInt64)? {
        var addrs: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addrs) == 0, let head = addrs else { return nil }
        defer { freeifaddrs(addrs) }

        var inbound: UInt64 = 0
        var outbound: UInt64 = 0
        var cursor = head
        while true {
            let entry = cursor.pointee
            if let data = entry.ifa_data, entry.ifa_addr?.pointee.sa_family == UInt8(AF_LINK) {
                let name = String(cString: entry.ifa_name)
                if name != "lo0" && !name.hasPrefix("utun") && !name.hasPrefix("awdl") && !name.hasPrefix("llw") {
                    let stats = data.assumingMemoryBound(to: if_data.self).pointee
                    inbound += UInt64(stats.ifi_ibytes)
                    outbound += UInt64(stats.ifi_obytes)
                }
            }
            guard let next = entry.ifa_next else { break }
            cursor = next
        }
        return (inbound, outbound)
    }

    /// 系统级「关闭睡眠」开关（合盖也不睡）
    static func isSystemSleepDisabled() -> Bool {
        let output = run("/usr/bin/pmset", ["-g"]).output
        for line in output.split(separator: "\n") where line.contains("SleepDisabled") {
            return line.split(separator: "\t").last.map { $0.trimmingCharacters(in: .whitespaces) } == "1"
                || line.trimmingCharacters(in: .whitespaces).hasSuffix("1")
        }
        return false
    }

    /// 最近一次进入睡眠的时间
    static func lastSleepDate() -> Date? {
        let output = run("/usr/bin/pmset", ["-g", "log"]).output
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        var latest: Date?
        for line in output.split(separator: "\n") where line.contains("Entering Sleep") {
            let stamp = line.split(separator: " ").prefix(3).joined(separator: " ")
            if let date = formatter.date(from: stamp) {
                if latest == nil || date > latest! { latest = date }
            }
        }
        return latest
    }

    static func bootDate() -> Date {
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        var timeval = timeval()
        var size = MemoryLayout<timeval>.stride
        if sysctl(&mib, 2, &timeval, &size, nil, 0) == 0 {
            return Date(timeIntervalSince1970: TimeInterval(timeval.tv_sec))
        }
        return Date()
    }

    struct AssertionInfo {
        let pid: Int
        let type: String
        let name: String
    }

    /// 直接问 IOKit 要断言列表。
    /// 注意：`pmset -g assertions` 在非 TTY 的 GUI 进程里会输出空内容，不能拿来当数据源。
    static func currentAssertions() -> [AssertionInfo] {
        var raw: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&raw) == kIOReturnSuccess,
              let dictionary = raw?.takeRetainedValue() as? [NSNumber: [[String: Any]]]
        else { return [] }

        var result: [AssertionInfo] = []
        for (pid, items) in dictionary {
            for item in items {
                let type = item["AssertType"] as? String ?? ""
                let name = item["AssertName"] as? String ?? ""
                result.append(AssertionInfo(pid: pid.intValue, type: type, name: name))
            }
        }
        return result
    }

    /// 当前谁在阻止系统睡眠（含别的 App）
    static func sleepPreventers() -> [String] {
        let interesting = ["PreventUserIdleSystemSleep", "NoIdleSleepAssertion", "PreventSystemSleep"]
        let ours = Set([Int(getpid())])
        var result: [String] = []
        for item in currentAssertions() where interesting.contains(item.type) {
            let who = ours.contains(item.pid) ? "本机 KeepOn" : "pid \(item.pid)"
            result.append("\(who) · \(item.type) · \(item.name)")
        }
        return Array(result.prefix(6))
    }

    /// 我们自己是否持有某条断言（自检用）
    static func hasOwnAssertion(named keyword: String) -> Bool {
        currentAssertions().contains { $0.pid == Int(getpid()) && $0.name.contains(keyword) }
    }
}
