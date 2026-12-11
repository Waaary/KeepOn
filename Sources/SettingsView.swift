import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var keeper: PowerKeeper
    @EnvironmentObject private var settings: AppSettings

    @State private var autoLaunch = LoginItem.isEnabled()
    @State private var busy = false
    @State private var tab = PreviewState.tab

    var body: some View {
        TabView(selection: $tab) {
            general.tabItem { Label("通用", systemImage: "gearshape") }.tag(0)
            gates.tabItem { Label("闸门", systemImage: "shield.lefthalf.filled") }.tag(1)
            authorize.tabItem { Label("授权", systemImage: "key") }.tag(2)
            about.tabItem { Label("关于", systemImage: "info.circle") }.tag(3)
        }
        .frame(width: 500, height: 420)
        .padding(.top, 4)
    }

    // MARK: - 通用

    private var general: some View {
        Form {
            Section("启动") {
                Toggle("开机自动启动", isOn: $autoLaunch)
                    .onChange(of: autoLaunch) { _, value in
                        if value { LoginItem.enable() } else { LoginItem.disable() }
                        autoLaunch = LoginItem.isEnabled()
                    }
                Toggle("检测到 Agent 任务时自动开始", isOn: $settings.autoStart)
                Toggle("自动开始时直接用合盖保活", isOn: $settings.autoLid)
                    .disabled(!settings.autoStart)
            }

            Section("合盖时") {
                Toggle("合盖后锁定屏幕", isOn: $settings.lockOnLid)
                Text("合盖保活时先锁屏再熄屏：内容不亮在别人眼前，解锁需要密码。关掉就只熄屏、不锁屏。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Agent 判定") {
                Stepper(value: $settings.graceMinutes, in: 1...60, step: 1) {
                    HStack {
                        Text("会话空闲宽限期")
                        Spacer()
                        Text("\(Int(settings.graceMinutes)) 分钟")
                            .foregroundStyle(.secondary)
                    }
                }
                Text("由随包的 keepon-hook 在每次工具调用时写一条会话记录，超过宽限期没有新记录就认为任务结束。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 闸门

    private var gates: some View {
        Form {
            Section("时长") {
                Picker("单次最长保活", selection: $settings.maxHours) {
                    Text("不限").tag(0.0)
                    Text("1 小时").tag(1.0)
                    Text("2 小时").tag(2.0)
                    Text("4 小时").tag(4.0)
                    Text("8 小时").tag(8.0)
                    Text("12 小时").tag(12.0)
                }
                .pickerStyle(.menu)
                Text(settings.hasTimeLimit
                     ? "到点无条件放开。温度与电量两道闸门照旧生效。"
                     : "默认不限制时长，只靠温度和电量两道闸门兜底；想更保守就选一个上限。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("电量") {
                Stepper(value: $settings.minBattery, in: 10...80, step: 5) {
                    HStack {
                        Text("电量下限")
                        Spacer()
                        Text("\(Int(settings.minBattery))%")
                            .foregroundStyle(.secondary)
                    }
                }
                Toggle("非合盖模式也要求接电源", isOn: $settings.requireAC)
            }

            Section("默认模式") {
                Toggle("点开始时默认带合盖保活", isOn: $settings.lidModeDefault)
                Text("开启后，面板上的主按钮会直接进入合盖保活（需要接电源与授权）。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 授权

    private var authorize: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: keeper.privilegeGranted ? "checkmark.seal.fill" : "lock.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(keeper.privilegeGranted ? Theme.teal : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(keeper.privilegeGranted ? "已完成授权" : "尚未授权")
                        .font(.system(size: 14, weight: .semibold))
                    Text(Privilege.sudoersPath)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Text("合盖保活需要临时关掉系统睡眠（pmset -a disablesleep 1）。这里只申请这一条命令的免密权限，别的命令照旧要密码。授权时系统会弹一次密码框，之后不再打扰。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button {
                    busy = true
                    let ok = Privilege.install()
                    busy = false
                    keeper.refreshAll()
                    keeper.banner = ok ? "授权完成，可以开启合盖保活了。" : "授权未完成。"
                } label: {
                    Text(busy ? "等待系统弹窗…" : "去授权")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(busy)

                Button {
                    busy = true
                    Privilege.uninstall()
                    busy = false
                    keeper.refreshAll()
                } label: {
                    Text("撤销授权")
                }
                .buttonStyle(GhostButtonStyle(tint: Theme.danger))
                .disabled(busy || !keeper.privilegeGranted)
            }

            Divider()

            HStack {
                Text("系统休眠开关")
                Spacer()
                Text(keeper.systemSleepDisabled ? "已关闭（SleepDisabled = 1）" : "正常（SleepDisabled = 0）")
                    .font(.system(size: 12))
                    .foregroundStyle(keeper.systemSleepDisabled ? Theme.warn : .secondary)
            }

            Text("卸载 App 前请先撤销授权，否则 /etc/sudoers.d 里会留下一条没人用的规则。")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()
        }
        .padding(18)
    }

    // MARK: - 关于

    private var about: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                BrandMark(size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("KeepOn")
                        .font(.system(size: 16, weight: .semibold))
                    Text("版本 \(Self.version) · 菜单栏常驻")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            Text("给长跑的 Agent 任务留一口气：菜单栏计时、三重熔断、合盖可选。默认只拦「空闲睡眠」，不碰系统休眠开关；只有打开合盖保活才动它，而且一结束就复位。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            Text("合盖保活依赖系统设置，重启或异常退出后可能残留 SleepDisabled = 1。面板和这里都会显示当前状态，随时可以手动复位。")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button {
                    NSApp.activate(ignoringOtherApps: true)
                    OnboardingWindow.show(force: true)
                } label: {
                    Text("重新查看引导")
                }
                .buttonStyle(GhostButtonStyle(tint: Theme.teal))

                Text("首次启动会自动弹出，五步走完就能用。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer()
        }
        .padding(18)
    }

    static var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }
}
