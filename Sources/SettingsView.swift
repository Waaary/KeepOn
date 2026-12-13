import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var keeper: PowerKeeper
    @EnvironmentObject private var settings: AppSettings

    @State private var autoLaunch = LoginItem.isEnabled()
    @State private var busy = false
    @State private var authorizationMessage: String?
    @State private var showCandidates = PreviewState.showCandidates
    @State private var candidates: [AppWatcher.Running] = []

    private var displaySleepBinding: Binding<Bool> {
        Binding(
            get: { !settings.preventDisplaySleep },
            set: { settings.preventDisplaySleep = !$0 }
        )
    }

    var body: some View {
        TabView(selection: $settings.selectedTab) {
            general.tabItem { Label("通用", systemImage: "gearshape") }.tag(0)
            gates.tabItem { Label("保活条件", systemImage: "shield.lefthalf.filled") }.tag(1)
            apps.tabItem { Label("自动化", systemImage: "app.badge.checkmark") }.tag(2)
            authorize.tabItem { Label("授权", systemImage: "key") }.tag(3)
            about.tabItem { Label("关于", systemImage: "info.circle") }.tag(4)
        }
        .frame(width: 520, height: 560)
        .tint(Theme.teal)
        .padding(.top, 4)
        .sheet(isPresented: $showCandidates) {
            candidateSheet
                .onAppear { candidates = AppWatcher.runningApps() }
        }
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

            Section("屏幕与锁定") {
                Toggle("合盖后锁定屏幕", isOn: $settings.lockOnLid)
                Text("合盖保活时先锁屏再熄屏：内容不亮在别人眼前，解锁需要密码。关掉就只熄屏、不锁屏。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("允许显示器睡眠（跟系统设置走）", isOn: displaySleepBinding)
                Text(settings.preventDisplaySleep
                     ? "保活期间屏幕保持常亮，合盖时仍会熄屏。"
                     : "保活期间屏幕照常按系统设置关闭，任务不受影响。")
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
                Picker("默认本次时长", selection: $settings.defaultSeconds) {
                    Text("不限").tag(0)
                    ForEach(Self.durationPresets, id: \.self) { value in
                        Text(AppSettings.durationText(value)).tag(value)
                    }
                    // 面板上临时改过的值不在预设里，也得能显示出来
                    if settings.defaultSeconds > 0 && !Self.durationPresets.contains(settings.defaultSeconds) {
                        Text(AppSettings.durationText(settings.defaultSeconds)).tag(settings.defaultSeconds)
                    }
                }
                .pickerStyle(.menu)
                Text(settings.hasTimeLimit
                     ? "每次开始保活默认用这个时长，到点无条件放开。面板上可以临时改成时/分/秒，不影响这里的默认值。"
                     : "默认不限制时长，只靠温度和电量两道闸门兜底；想更保守就选一个上限。面板上随时能临时改。")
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
                Toggle("仅在接入电源时保活", isOn: $settings.requireAC)
                Text("合盖保活始终需要接入电源。使用电池时，电量低于下限会停止保活。")
                    .font(.caption).foregroundStyle(.secondary)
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

    // MARK: - 按 App

    private var apps: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("规则里的 App 一启动就自动开始保活，全部退出后自动放开。手动开的保活不受它影响。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 9) {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 14))
                    .foregroundStyle(settings.downloadWatch ? Theme.teal : Color.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text("下载文件时自动保活")
                        .font(.system(size: 12, weight: .medium))
                    Text("看网卡持续下行流量，掉速约 20 秒后放开")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("下载时保活", isOn: $settings.downloadWatch)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(Theme.teal)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )

            if settings.watchedApps.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "app.dashed")
                        .font(.system(size: 22))
                        .foregroundStyle(.tertiary)
                    Text("还没有规则")
                        .font(.system(size: 12, weight: .medium))
                    Text("点下面的按钮，从正在运行的 App 里挑，或者直接选一个 .app。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.primary.opacity(0.035))
                )
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(settings.watchedApps) { app in
                            watchedRow(app)
                        }
                    }
                }
                .frame(height: min(CGFloat(settings.watchedApps.count) * 48 + 4, 200))
            }

            HStack(spacing: 8) {
                Button {
                    candidates = AppWatcher.runningApps()
                    showCandidates = true
                } label: {
                    Text("从运行中的 App 添加…")
                }
                .buttonStyle(PrimaryButtonStyle())

                Button {
                    chooseAppFile()
                } label: {
                    Text("选择应用…")
                }
                .buttonStyle(GhostButtonStyle(tint: Theme.teal))
            }

            Toggle("触发时直接用合盖保活", isOn: $settings.appWatchLid)
                .font(.system(size: 12))
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(Theme.teal)
            Text("开启后，规则触发时直接进入合盖保活（需要接电源和授权）；关掉就只防空闲睡眠。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func watchedRow(_ app: WatchedApp) -> some View {
        let running = keeper.triggeredApps.contains(app.name)
        return HStack(spacing: 10) {
            if let icon = AppWatcher.icon(for: app.bundleID) {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 24, height: 24)
            } else {
                Image(systemName: "app")
                    .font(.system(size: 18))
                    .frame(width: 24, height: 24)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(app.name)
                        .font(.system(size: 12.5, weight: .medium))
                    if running {
                        Circle().fill(Theme.teal).frame(width: 5, height: 5)
                    }
                }
                Text(app.bundleID)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 4)
            Toggle("为 \(app.name) 启用保活", isOn: Binding(
                get: { app.enabled },
                set: { _ in settings.toggleWatched(bundleID: app.bundleID) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            Button {
                settings.removeWatched(bundleID: app.bundleID)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.danger)
            }
            .buttonStyle(.plain)
            .help("删除这条规则")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }

    private var candidateSheet: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("正在运行的 App")
                .font(.system(size: 14, weight: .semibold))
            if candidates.isEmpty {
                Text("没读到前台 App。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 18)
            } else {
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(candidates) { item in
                            let added = settings.isWatched(item.bundleID)
                            Button {
                                settings.addWatched(bundleID: item.bundleID, name: item.name)
                                showCandidates = false
                            } label: {
                                HStack(spacing: 10) {
                                    if let icon = item.icon {
                                        Image(nsImage: icon)
                                            .resizable()
                                            .frame(width: 22, height: 22)
                                    }
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.name)
                                            .font(.system(size: 12.5, weight: .medium))
                                            .foregroundStyle(.primary)
                                        Text(item.bundleID)
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(.tertiary)
                                    }
                                    Spacer()
                                    if added {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(Theme.teal)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(Color.primary.opacity(0.04))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(height: 260)
            }
            HStack {
                Spacer()
                Button("取消") { showCandidates = false }
                    .buttonStyle(GhostButtonStyle())
            }
        }
        .padding(18)
        .frame(width: 380)
    }

    private func chooseAppFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "添加"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let info = AppWatcher.info(at: url) else {
            keeper.banner = "读不到这个 App 的 bundle id，换一个试试。"
            return
        }
        settings.addWatched(bundleID: info.bundleID, name: info.name)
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
                    authorizationMessage = ok ? nil : "授权未完成，仍可使用普通保活。"
                } label: {
                    Text(busy ? "等待系统弹窗…" : "去授权")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(busy || keeper.privilegeGranted)

                Button {
                    busy = true
                    authorizationMessage = Privilege.uninstall() ? nil : "未能撤销授权。"
                    busy = false
                    keeper.refreshAll()
                } label: {
                    Text("撤销授权")
                }
                .buttonStyle(GhostButtonStyle(tint: Theme.danger))
                .disabled(busy || !keeper.privilegeGranted || keeper.mode == .lid || keeper.systemSleepDisabled)
            }

            Divider()

            HStack {
                Text("系统休眠开关")
                Spacer()
                Text(keeper.systemSleepDisabled ? "已关闭（SleepDisabled = 1）" : "正常（SleepDisabled = 0）")
                    .font(.system(size: 12))
                    .foregroundStyle(keeper.systemSleepDisabled ? Theme.warn : .secondary)
            }

            if keeper.mode == .lid {
                Text("请先关闭合盖保活，再撤销授权。")
            } else if keeper.systemSleepDisabled {
                Text("恢复后 Mac 将按系统设置睡眠。这也会覆盖其他工具对睡眠开关的修改。")
                    .font(.callout)
                Button("恢复系统睡眠") {
                    authorizationMessage = keeper.restoreSleep() ? "系统睡眠已恢复。" : "恢复失败，请检查授权后重试。"
                }
                .disabled(!keeper.privilegeGranted || busy)
            }
            if let authorizationMessage { Text(authorizationMessage).font(.callout) }
            Text("卸载 KeepOn 前，请先撤销授权。")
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

    /// 设置里能直接选的时长档位（秒）
    static let durationPresets: [Int] = [1800, 3600, 7200, 14400, 28800, 43200]
}
