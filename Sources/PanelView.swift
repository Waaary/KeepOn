import SwiftUI
import AppKit

struct PanelView: View {
    @EnvironmentObject private var keeper: PowerKeeper
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.openSettings) private var openSettings
    @State private var showingDuration = false
    @State private var lidDraft = false
    @State private var showingApps = false

    private var wantsLid: Bool { keeper.isActive ? keeper.mode == .lid : lidDraft }
    private var blocked: String? {
        keeper.isActive ? nil : keeper.blockingReasons(lid: wantsLid).first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                BrandMark(size: 28).accessibilityHidden(true)
                Text("KeepOn").font(.headline)
                Spacer()
                StatusPill(active: keeper.isActive, text: keeper.isActive ? keeper.mode.title : "未开启")
            }
            systemTimes
            Divider()
            notices
            if keeper.isActive { timer }
            presets
            action
            Divider()
            modeRow
            row("display", "开启显示器常亮", settings.preventDisplaySleep ? "保活期间常亮，合盖仍熄屏" : "按系统设置熄屏") {
                Toggle("开启显示器常亮", isOn: $settings.preventDisplaySleep)
            }
            row("terminal", "Agent 运行时自动保活", agentHint) {
                Toggle("检测到 Agent 任务时自动开始", isOn: $settings.autoStart)
            }
            Button { showingApps.toggle() } label: {
                row("app.badge.checkmark", "按 APP 保活", appHint) {
                    Image(systemName: "plus.circle").font(.title3).foregroundStyle(Color.accentColor)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("添加或管理自动保活的 App")
            .popover(isPresented: $showingApps, arrowEdge: .trailing) {
                AppWatchPicker()
            }
            watchedApps
            row("arrow.down.circle", "下载时保活", downloadHint) {
                Toggle("下载时保活", isOn: $settings.downloadWatch)
            }
            Divider()
            footer
        }
        .toggleStyle(.switch)
        .padding(16).frame(width: Theme.panelWidth)
        .onAppear { keeper.refreshAll(); resetMode() }
        .onChange(of: keeper.isActive) { _, active in
            showingDuration = false
            if !active { resetMode() }
        }
        .onChange(of: settings.lidModeDefault) { _, value in lidDraft = value && keeper.hasLid }
    }

    private func resetMode() {
        lidDraft = settings.lidModeDefault && keeper.hasLid
    }

    private var agentHint: String {
        if keeper.pausedRules.contains(.auto) { return "已暂停，等待当前任务结束" }
        if keeper.isActive && keeper.origin == .auto { return "Agent 任务保活中" }
        if !settings.autoStart { return "通过 keepon-hook 检测任务" }
        if keeper.isActive { return "已开启自动检测" }
        return keeper.sessions.isEmpty ? "等待 Agent 任务" : "已检测到 Agent 任务"
    }

    private func showSettings(_ tab: Int) {
        settings.selectedTab = tab
        NSApp.activate(ignoringOtherApps: true)
        openSettings()
    }

    @ViewBuilder private var notices: some View {
        if keeper.systemSleepDisabled && keeper.mode != .lid {
            HStack {
                Label("系统睡眠已关闭", systemImage: "exclamationmark.triangle.fill")
                Spacer()
                Button("检查…") { showSettings(3) }
            }.font(.callout)
        }
        if let message = blocked ?? keeper.banner {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: blocked == nil ? "info.circle" : "exclamationmark.triangle")
                Text(message).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if blocked == nil {
                    Button("关闭提示", systemImage: "xmark.circle.fill") { keeper.banner = nil }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).help("关闭提示")
                }
            }.font(.callout).foregroundStyle(.secondary)
        }
    }

    private var timer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(keeper.elapsedText).font(.system(size: 30, weight: .medium, design: .rounded))
                    .accessibilityLabel("已保活 \(keeper.elapsedText)")
                Spacer()
                Text(keeper.remainingText.map { "剩余 \($0)" } ?? "不限时").foregroundStyle(.secondary)
            }.monospacedDigit()
            if keeper.sessionSeconds > 0 {
                ProgressView(value: min(keeper.elapsed, Double(keeper.sessionSeconds)), total: Double(keeper.sessionSeconds))
                    .accessibilityLabel("本次保活进度")
            }
            HStack {
                Text(source)
                Spacer()
                if keeper.wasInterrupted { Label("睡眠曾中断保活", systemImage: "moon.zzz") }
            }.font(.caption).foregroundStyle(.secondary)
        }
    }

    private var source: String {
        switch keeper.origin {
        case .manual: return "手动开始"
        case .auto: return "Agent 任务"
        case .app: return "App 自动开始"
        case .download: return "下载自动开始"
        }
    }

    private var presets: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(keeper.isActive ? (keeper.origin == .manual ? "重新计时" : "重新计时（转为手动）") : "快速开始")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button("自定义时间…", systemImage: "timer") { showingDuration.toggle() }
                    .buttonStyle(.borderless)
                    .popover(isPresented: $showingDuration, arrowEdge: .trailing) {
                        DurationEditor(initial: keeper.isActive ? keeper.sessionSeconds : settings.defaultSeconds,
                                       restarting: keeper.isActive, blocked: blocked) { seconds in
                            keeper.startPreset(seconds, lid: wantsLid)
                        }
                    }
            }
            HStack(spacing: 4) {
                ForEach([0, 300, 900, 1800, 3600, 7200, 14400], id: \.self) { value in
                    let title = AppSettings.durationText(value)
                    Button {
                        keeper.startPreset(value, lid: wantsLid)
                    } label: {
                        Text(value == 0 ? "不限" : value < 3600 ? "\(value / 60)分" : "\(value / 3600)时")
                            .frame(maxWidth: .infinity).lineLimit(1)
                    }
                    .controlSize(.small)
                    .accessibilityLabel((keeper.isActive ? "重新计时，" : "开始保活，") + title)
                    .help(keeper.isActive ? "从现在起手动保活：\(title)" : "开始保活：\(title)")
                }
            }.disabled(blocked != nil)
        }
    }

    @ViewBuilder private var action: some View {
        if keeper.isActive {
            Button { keeper.stop() } label: {
                Label("结束保活", systemImage: "stop.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .background(Color(red: 0.79, green: 0.15, blue: 0.17), in: RoundedRectangle(cornerRadius: 7))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
        } else {
            Button {
                keeper.start(lid: wantsLid, seconds: settings.defaultSeconds)
            } label: {
                Label("开始保活", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }.buttonStyle(.borderedProminent).controlSize(.large).disabled(blocked != nil)
                .help("默认时长：\(AppSettings.durationText(settings.defaultSeconds))")
        }
    }

    private var modeRow: some View {
        row("laptopcomputer", "合盖保活", lidHint) {
            if !keeper.privilegeGranted && keeper.hasLid {
                Button("授权…") { showSettings(3) }
            }
            if keeper.privilegeGranted || wantsLid {
                Toggle("合盖保活", isOn: Binding(get: { wantsLid }, set: { enabled in
                    if keeper.isActive { keeper.changeLidMode(enabled) }
                    else { lidDraft = enabled }
                }))
                .disabled(!wantsLid && !keeper.hasLid)
            }
        }
    }

    private var lidHint: String {
        if !keeper.hasLid { return "此 Mac 不支持合盖保活" }
        if !keeper.privilegeGranted { return "普通保活无需授权" }
        if !wantsLid { return "仅防止空闲睡眠" }
        return settings.lockOnLid ? "合盖时锁屏并熄屏" : "合盖时仅熄屏，不锁定"
    }

    private var appHint: String {
        if keeper.pausedRules.contains(.app) { return "已暂停，等待相关 APP 退出" }
        if settings.watchedApps.isEmpty { return "添加 APP，启动时自动保活" }
        return "已启用 \(settings.watchedApps.filter(\.enabled).count) 个 · 运行中 \(keeper.triggeredApps.count) 个"
    }

    @ViewBuilder private var watchedApps: some View {
        if !settings.watchedApps.isEmpty {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(settings.watchedApps) { app in
                        HStack(spacing: 7) {
                            if let icon = AppWatcher.icon(for: app.id) {
                                Image(nsImage: icon).resizable().frame(width: 18, height: 18)
                            }
                            Text(app.name).lineLimit(1).truncationMode(.middle).help(app.name)
                            Spacer(minLength: 2)
                            Text(!app.enabled ? "已停用" : AppWatcher.isRunning(app.id) ? "运行中" : "等待启动")
                                .font(.caption).foregroundStyle(.secondary).fixedSize()
                            Button("移除 \(app.name)", systemImage: "minus.circle") {
                                settings.removeWatched(bundleID: app.id)
                                keeper.evaluateAppWatch()
                            }
                            .buttonStyle(.borderless).labelStyle(.iconOnly)
                            .help("移除 \(app.name) 的保活规则")
                        }.frame(height: 28)
                    }
                }.padding(.trailing, 6)
            }
            .frame(height: CGFloat(min(3, settings.watchedApps.count)) * 28)
            .padding(.leading, 28)
        }
    }

    private var downloadHint: String {
        if !settings.downloadWatch { return "持续下载时自动开始" }
        if keeper.pausedRules.contains(.download) { return "已暂停，等待本次下载结束" }
        return "当前下行 " + ByteCountFormatter.string(fromByteCount: Int64(keeper.downloadSpeed), countStyle: .binary) + "/s"
    }

    private func row<Control: View>(_ icon: String, _ title: String, _ hint: String,
                                    @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon).frame(width: 19).foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(hint).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(hint)
            }
            Spacer(minLength: 2)
            control().labelsHidden().controlSize(.small).fixedSize()
        }
    }

    private var systemTimes: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text("距上次睡眠 \(keeper.sinceLastSleepText)").fixedSize()
                Spacer(minLength: 8)
                Text("已开机 \(keeper.uptimeText)").fixedSize()
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("距上次睡眠 \(keeper.sinceLastSleepText)")
                Text("已开机 \(keeper.uptimeText)")
            }
        }.font(.caption).monospacedDigit().foregroundStyle(.secondary)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button("设置…", systemImage: "gearshape") { showSettings(settings.selectedTab) }.keyboardShortcut(",")
            Button("使用引导", systemImage: "book") { OnboardingWindow.show(force: true) }
            Spacer()
            Button("退出 KeepOn") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }.buttonStyle(.borderless)
    }
}

struct MenuBarLabel: View {
    @ObservedObject var keeper: PowerKeeper

    var body: some View {
        MenuBarClock(active: keeper.isActive, elapsed: keeper.elapsed)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(keeper.isActive ? "KeepOn，\(keeper.mode.title)，已运行 \(keeper.elapsedText)" : "KeepOn，未开启")
    }
}

struct MenuBarClock: View {
    let active: Bool
    let elapsed: TimeInterval

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: active ? "bolt.fill" : "bolt").frame(width: 14)
            Text(Self.timeText(active ? elapsed : 0))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                .frame(width: 62)
        }
    }

    static func timeText(_ elapsed: TimeInterval) -> String {
        let total = Int(elapsed)
        if total >= 360_000 { return "\(total / 86400)天 \(total / 3600 % 24)时" }
        return String(format: "%02d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
    }
}
