import Foundation

/// 只对下行计数做差。接口切换、计数器回绕或读取失败时重新建立基线。
struct DownloadDetector {
    private var last: (bytes: UInt64, time: Date)?
    var hasSample: Bool { last != nil }
    private var lastFast: Date?
    private(set) var fastSamples = 0
    private(set) var speed: Double = 0
    private(set) var active = false

    mutating func sample(_ inbound: UInt64?, at time: Date) {
        speed = 0
        if let inbound, let last, inbound >= last.bytes, time > last.time {
            speed = Double(inbound - last.bytes) / time.timeIntervalSince(last.time)
        }
        last = inbound.map { ($0, time) }
        if speed > 400 * 1024 {
            fastSamples += 1
            lastFast = time
            if fastSamples >= 2 { active = true }
        } else {
            fastSamples = 0
            if let lastFast, time.timeIntervalSince(lastFast) >= 20 { active = false }
        }
    }
}
