import Foundation
import Darwin

/// 锁屏。用的是 macOS 自带的 login.framework 私有入口（多年稳定，无需辅助功能权限），
/// 失败时退到「启动屏保」——只要系统开了「进入屏保后立即要求密码」，效果一样。
enum ScreenLock {

    /// 只检查能不能拿到锁屏入口，不真的锁
    static func isAvailable() -> Bool {
        let path = "/System/Library/PrivateFrameworks/login.framework/Versions/Current/login"
        guard let handle = dlopen(path, RTLD_LAZY) else { return false }
        defer { dlclose(handle) }
        return dlsym(handle, "SACLockScreenImmediate") != nil
    }

    @discardableResult
    static func lock() -> Bool {
        let path = "/System/Library/PrivateFrameworks/login.framework/Versions/Current/login"
        if let handle = dlopen(path, RTLD_LAZY) {
            defer { dlclose(handle) }
            if let symbol = dlsym(handle, "SACLockScreenImmediate") {
                typealias LockFunction = @convention(c) () -> Int32
                let lock = unsafeBitCast(symbol, to: LockFunction.self)
                return lock() == 0
            }
        }
        // 启动屏保不等于锁定成功。
        _ = fallback()
        return false
    }

    private static func fallback() -> Bool {
        let result = SystemProbe.run("/usr/bin/open", ["-a", "ScreenSaverEngine"])
        return result.status == 0
    }
}
