import Foundation

/// 管理「免密开关系统休眠」这一次性授权。
/// 走的是 sudoers 白名单：只放行 /usr/bin/pmset -a disablesleep 0|1，其它任何命令仍要密码。
enum Privilege {

    static var sudoersPath: String {
        "/private/etc/sudoers.d/keepon-\(getuid())"
    }

    /// 用 sudo -l 判断规则是否已经生效，不执行任何写操作
    static func isGranted() -> Bool {
        let result = SystemProbe.run("/usr/bin/sudo", [
            "-n", "-l", "/usr/bin/pmset", "-a", "disablesleep", "1"
        ])
        return result.status == 0
    }

    static func bundledInstaller() -> URL? {
        Bundle.main.url(forResource: "install-privilege", withExtension: "sh")
            ?? Bundle.main.bundleURL
                .appendingPathComponent("Contents/Resources/install-privilege.sh")
    }

    static func bundledUninstaller() -> URL? {
        Bundle.main.url(forResource: "uninstall-privilege", withExtension: "sh")
            ?? Bundle.main.bundleURL
                .appendingPathComponent("Contents/Resources/uninstall-privilege.sh")
    }

    /// 弹出系统授权框执行脚本。返回是否成功。
    @discardableResult
    static func runPrivileged(script: URL) -> Bool {
        let command = "/bin/bash '\(script.path)' \(getuid())"
        let prompt = "KeepOn 需要一次授权，以便当前账户今后免密开关「系统休眠」设置。"
        let source = """
        on run argv
        do shell script (item 1 of argv) with administrator privileges with prompt (item 2 of argv)
        end run
        """
        let result = SystemProbe.run("/usr/bin/osascript", ["-e", source, command, prompt])
        return result.status == 0
    }

    static func install() -> Bool {
        guard let script = bundledInstaller() else { return false }
        guard runPrivileged(script: script) else { return false }
        return isGranted()
    }

    @discardableResult
    static func uninstall() -> Bool {
        guard let script = bundledUninstaller() else { return false }
        return runPrivileged(script: script)
    }

    /// 设置系统休眠开关，只有规则已授权时才会成功
    @discardableResult
    static func setSystemSleepDisabled(_ disabled: Bool) -> Bool {
        let result = SystemProbe.run("/usr/bin/sudo", [
            "-n", "/usr/bin/pmset", "-a", "disablesleep", disabled ? "1" : "0"
        ])
        return result.status == 0
    }
}
