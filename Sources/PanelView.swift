import SwiftUI
import AppKit

struct PanelView: View {
    @EnvironmentObject private var keeper: PowerKeeper
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.openSettings) private var openSettings
    @State private var hours = 0
    @State private var minutes = 0
    @State private var seconds = 0
    @State private var lidDraft = false

    private var draft: Int { hours * 3600 + minutes * 60 + seconds }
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
            notices
            if keeper.isActive { timer }
            modeRow
            Divider()
            presets
            action
            Divider()
            row("display", "允许显示器睡眠", settings.preventDisplaySleep ? "保活时保持屏幕常亮" : "按系统设置熄屏") {
                Toggle("允许显示器睡眠", isOn: Binding(get: { !settings.preventDisplaySleep }, set: { settings.preventDisplaySleep = !$0 }))
            }
            row("app.badge.checkmark", "按 App 保活", appHint) {
                Button(settings.watchedApps.isEmpty ? "添加…" : "管理…") { showSettings(2) }
            }
            row("arrow.down.circle", "下载时保活", downloadHint) {
                Toggle("下载时保活", isOn: $settings.downloadWatch)
            }
            Divider()
            footer
        }
        .toggleStyle(.switch)
        .padding(16).frame(width: Theme.panelWidth)
        .onAppear { keeper.refreshAll(); resetDraft() }
        .onChange(of: keeper.isActive) { _, active in if !active { resetDraft() } }
        .onChange(of: settings.defaultSeconds) { _, _ in resetDraft() }
        .onChange(of: settings.lidModeDefault) { _, value in lidDraft = value }
    }

    private func resetDraft() {
        let value = settings.defaultSeconds
        hours = value / 3600
        minutes = value / 60 % 60
        seconds = value % 60
        lidDraft = settings.lidModeDefault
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
            Text(keeper.isActive ? (keeper.origin == .manual ? "重新计时" : "重新计时（转为手动）") : "快速开始")
                .font(.subheadline.weight(.medium))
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
                Label("结束保活", systemImage: "stop.fill").frame(maxWidth: .infinity)
            }.controlSize(.large)
        } else {
            HStack {
                Text("自定").foregroundStyle(.secondary)
                Spacer()
                unit("时", $hours, 99)
                unit("分", $minutes, 59)
                unit("秒", $seconds, 59)
            }
            Button {
                keeper.start(lid: wantsLid, seconds: draft)
            } label: {
                Label("开始\(wantsLid ? "合盖" : "")保活 · \(AppSettings.durationText(draft))", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }.buttonStyle(.borderedProminent).controlSize(.large).disabled(blocked != nil)
        }
    }

    private func unit(_ label: String, _ value: Binding<Int>, _ maximum: Int) -> some View {
        Stepper(value: value, in: 0...maximum) {
            Text("\(value.wrappedValue) \(label)").monospacedDigit().frame(width: 42, alignment: .trailing)
        }.fixedSize()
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
                .disabled(!wantsLid && (!keeper.hasLid || !keeper.battery.isOnAC))
            }
        }
    }

    private var lidHint: String {
        if !keeper.hasLid { return "此 Mac 不支持合盖保活" }
        if !keeper.privilegeGranted { return "普通保活无需授权" }
        if !keeper.battery.isOnAC { return "请接入电源" }
        if !wantsLid { return "仅防止空闲睡眠" }
        return settings.lockOnLid ? "合盖时锁屏并熄屏" : "合盖时仅熄屏，不锁定"
    }

    private var appHint: String {
        if keeper.pausedRules.contains(.app) { return "已暂停，等待相关 App 退出" }
        if !keeper.triggeredApps.isEmpty { return keeper.triggeredApps.joined(separator: "、") + " 正在运行" }
        if settings.watchedApps.isEmpty { return "尚未添加 App" }
        return "已启用 \(settings.watchedApps.filter(\.enabled).count) 条规则"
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

    @ViewBuilder private var footer: some View {
        HStack {
            Text("距上次睡眠 \(keeper.sinceLastSleepText)")
            Spacer()
            Text("已开机 \(keeper.uptimeText)")
        }.font(.caption).foregroundStyle(.secondary)
        HStack(spacing: 12) {
            Button("设置…", systemImage: "gearshape") { showSettings(settings.selectedTab) }.keyboardShortcut(",")
            Button("刷新", systemImage: "arrow.clockwise") { keeper.refreshAll() }
                .labelStyle(.iconOnly).help("刷新系统状态")
            Spacer()
            Button("退出 KeepOn") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }.buttonStyle(.borderless)
    }
}

struct MenuBarLabel: View {
    @ObservedObject var keeper: PowerKeeper

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: keeper.isActive ? "bolt.fill" : "bolt.slash")
            if keeper.isActive { Text(keeper.elapsedText).monospacedDigit() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(keeper.isActive ? "KeepOn，\(keeper.mode.title)，已运行 \(keeper.elapsedText)" : "KeepOn，未开启")
    }
}
