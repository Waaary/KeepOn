import SwiftUI
import AppKit

/// 面板的目标：一屏看全、一下点到位。
/// 上面是「这一次要保多久」，中间是开始/结束，下面是四个开关。没有第二层菜单。
struct PanelView: View {
    @EnvironmentObject private var keeper: PowerKeeper
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.openSettings) private var openSettings

    @State private var hours = 0
    @State private var minutes = 0
    @State private var seconds = 0
    @State private var loaded = false

    private var draftSeconds: Int { hours * 3600 + minutes * 60 + seconds }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if let banner = keeper.banner {
                bannerView(banner)
            }
            timerBlock
            presetRow
            customRow
            actionButton
            switchCard
            footer
        }
        .padding(13)
        .frame(width: Theme.panelWidth)
        .onAppear {
            keeper.refreshAll()
            guard !loaded else { return }
            load(settings.defaultSeconds)
            loaded = true
        }
    }

    private func load(_ total: Int) {
        hours = total / 3600
        minutes = (total % 3600) / 60
        seconds = total % 60
    }

    // MARK: - 头部

    private var header: some View {
        HStack(spacing: 9) {
            BrandMark(size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text("KeepOn")
                    .font(.system(size: 13.5, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            StatusPill(active: keeper.isActive, text: keeper.isActive ? "运行中" : "未开启")
        }
    }

    private var subtitle: String {
        if keeper.isActive { return keeper.mode.title }
        return "合盖任务接着跑"
    }

    private func bannerView(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 9))
                .foregroundStyle(Theme.warn)
            Text(text)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.warn.opacity(0.12))
        )
    }

    // MARK: - 计时

    private var timerBlock: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(keeper.isActive ? keeper.elapsedText : "00:00")
                .font(.system(size: 29, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(
                    keeper.isActive
                        ? AnyShapeStyle(Theme.gradient)
                        : AnyShapeStyle(Color.secondary.opacity(0.45))
                )
            Spacer()
            Text(timerCaption)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.top, 1)
    }

    private var timerCaption: String {
        guard keeper.isActive else { return "还没开始" }
        if let remaining = keeper.remainingText {
            return "还剩 \(remaining)\n本次 \(keeper.limitText)"
        }
        return "不限时\n想停就停"
    }

    // MARK: - 一键档位

    private var presetRow: some View {
        HStack(spacing: 4) {
            ForEach(Self.presets, id: \.seconds) { preset in
                presetChip(preset)
            }
        }
    }

    private struct Preset: Identifiable {
        let title: String
        let seconds: Int
        var id: Int { seconds }
    }

    private static let presets: [Preset] = [
        Preset(title: "∞", seconds: 0),
        Preset(title: "5m", seconds: 300),
        Preset(title: "15m", seconds: 900),
        Preset(title: "30m", seconds: 1800),
        Preset(title: "1h", seconds: 3600),
        Preset(title: "2h", seconds: 7200),
        Preset(title: "4h", seconds: 14400)
    ]

    /// 点一下就直接按这一档开（参考 Amphetamine 的一键会话），不用「选完再点开始」。
    private func presetChip(_ preset: Preset) -> some View {
        let selected = keeper.isActive
            ? keeper.sessionSeconds == preset.seconds
            : draftSeconds == preset.seconds
        return Button {
            load(preset.seconds)
            keeper.startPreset(preset.seconds, lid: settings.lidModeDefault && keeper.privilegeGranted)
        } label: {
            Text(preset.title)
                .font(.system(size: 11, weight: selected ? .semibold : .regular, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(selected ? Theme.teal.opacity(0.18) : Color.primary.opacity(0.05))
                )
                .foregroundStyle(selected ? Theme.teal : Color.secondary)
        }
        .buttonStyle(.plain)
        .help(preset.seconds == 0 ? "不限时" : "保活 \(preset.title)")
    }

    // MARK: - 自定义时长

    private var customRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "timer")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            unitStepper("时", value: $hours, range: 0...99)
            unitStepper("分", value: $minutes, range: 0...59)
            unitStepper("秒", value: $seconds, range: 0...59)
            Spacer(minLength: 0)
        }
        .disabled(keeper.isActive)
        .opacity(keeper.isActive ? 0.4 : 1)
    }

    private func unitStepper(_ unit: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        HStack(spacing: 2) {
            Text("\(value.wrappedValue)")
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(minWidth: 18)
            Text(unit)
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
            VStack(spacing: 1) {
                stepArrow("chevron.up") {
                    value.wrappedValue = min(range.upperBound, value.wrappedValue + 1)
                }
                stepArrow("chevron.down") {
                    value.wrappedValue = max(range.lowerBound, value.wrappedValue - 1)
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }

    private func stepArrow(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 6.5, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 14, height: 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 主按钮

    private var actionButton: some View {
        Group {
            if keeper.isActive {
                Button {
                    keeper.stop(reason: "手动关闭")
                } label: {
                    Text("结束保活")
                }
                .buttonStyle(DangerButtonStyle())
            } else {
                Button {
                    keeper.start(
                        lid: settings.lidModeDefault && keeper.privilegeGranted,
                        seconds: draftSeconds
                    )
                } label: {
                    Text(startTitle)
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
    }

    private var startTitle: String {
        let limit = draftSeconds == 0 ? "不限时" : AppSettings.durationText(draftSeconds)
        return settings.lidModeDefault ? "开始 · 合盖也跑 · \(limit)" : "开始 · \(limit)"
    }

    // MARK: - 开关区

    private var switchCard: some View {
        Card {
            VStack(spacing: 0) {
                switchRow(
                    icon: "laptopcomputer",
                    title: "合盖保活",
                    hint: lidHint,
                    isOn: lidBinding,
                    enabled: keeper.hasLid && keeper.privilegeGranted
                )
                divider
                switchRow(
                    icon: "display",
                    title: "允许熄屏",
                    hint: settings.preventDisplaySleep ? "屏幕跟着常亮，费电但看得见" : "屏幕该黑就黑，任务照跑",
                    isOn: displayBinding,
                    enabled: true
                )
                divider
                switchRow(
                    icon: "app.badge.checkmark",
                    title: "按 App 保活",
                    hint: appWatchHint,
                    isOn: appWatchBinding,
                    enabled: !settings.watchedApps.isEmpty
                )
                divider
                switchRow(
                    icon: "arrow.down.circle",
                    title: "下载时保活",
                    hint: downloadHint,
                    isOn: downloadBinding,
                    enabled: true
                )
            }
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.06))
            .frame(height: 1)
            .padding(.leading, 24)
    }

    private func switchRow(
        icon: String,
        title: String,
        hint: String,
        isOn: Binding<Bool>,
        enabled: Bool
    ) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundStyle(isOn.wrappedValue ? Theme.teal : Color.secondary.opacity(0.7))
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                Text(hint)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .tint(Theme.teal)
                .disabled(!enabled)
                .opacity(enabled ? 1 : 0.4)
        }
        .padding(.vertical, 6)
    }

    private var lidHint: String {
        if !keeper.hasLid { return "这台机器没有屏幕盖" }
        if !keeper.privilegeGranted { return "先去「设置 → 授权」" }
        if !keeper.battery.isOnAC { return "插上电源后才能开" }
        if keeper.mode == .lid {
            return "合盖后\(settings.lockOnLid ? "锁屏 + " : "")熄屏，任务不停"
        }
        return "接电源 · 电量 ≥ \(Int(settings.minBattery))% · 到点放开"
    }

    private var appWatchHint: String {
        let count = settings.watchedApps.filter(\.enabled).count
        if count == 0 { return "还没添加规则，去设置里加" }
        if keeper.triggeredApps.isEmpty { return "\(count) 条规则 · 都没在跑" }
        let names = keeper.triggeredApps.prefix(2).joined(separator: "、")
        let more = keeper.triggeredApps.count > 2 ? " 等 \(keeper.triggeredApps.count) 个" : ""
        return "\(names)\(more) 在跑\(keeper.origin == .app ? " · 已保活" : "")"
    }

    private var downloadHint: String {
        guard settings.downloadWatch else { return "有持续下载时自动开始" }
        if keeper.origin == .download { return "正在下载 · 已自动保活" }
        if keeper.downloadSpeed > 0 { return "当前 \(speedText(keeper.downloadSpeed))" }
        return "等下载开始"
    }

    private func speedText(_ bytes: Double) -> String {
        if bytes > 1024 * 1024 { return String(format: "%.1f MB/s", bytes / 1024 / 1024) }
        return String(format: "%.0f KB/s", bytes / 1024)
    }

    private var displayBinding: Binding<Bool> {
        Binding(
            get: { !settings.preventDisplaySleep },
            set: { settings.preventDisplaySleep = !$0 }
        )
    }

    private var appWatchBinding: Binding<Bool> {
        Binding(
            get: { settings.watchedApps.contains { $0.enabled } },
            set: { on in
                for index in settings.watchedApps.indices {
                    settings.watchedApps[index].enabled = on
                }
                keeper.evaluateAppWatch()
            }
        )
    }

    private var downloadBinding: Binding<Bool> {
        Binding(
            get: { settings.downloadWatch },
            set: { settings.downloadWatch = $0 }
        )
    }

    private var lidBinding: Binding<Bool> {
        Binding(
            get: { keeper.isActive && keeper.mode == .lid },
            set: { on in
                if on {
                    if keeper.isActive { keeper.stop(reason: "切换为合盖保活") }
                    keeper.start(lid: true)
                } else if keeper.mode == .lid {
                    keeper.stop(reason: "关闭合盖保活")
                }
            }
        )
    }

    // MARK: - 底部

    private var footer: some View {
        VStack(spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: "moon.zzz")
                    .font(.system(size: 8.5))
                    .foregroundStyle(.tertiary)
                Text("距上次睡眠 \(keeper.sinceLastSleepText)")
                Text("·")
                Text("已开机 \(keeper.uptimeText)")
                if keeper.wasInterrupted {
                    Text("·")
                    Text("被打断过")
                        .foregroundStyle(Theme.warn)
                }
                Spacer()
            }
            .font(.system(size: 9.5))
            .foregroundStyle(.secondary)
            .lineLimit(1)

            HStack(spacing: 6) {
                Button {
                    NSApp.activate(ignoringOtherApps: true)
                    openSettings()
                } label: {
                    Label("设置", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(GhostButtonStyle())

                Button {
                    keeper.refreshAll()
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .buttonStyle(GhostButtonStyle())

                Spacer()

                Button {
                    NSApp.terminate(nil)
                } label: {
                    Label("退出", systemImage: "power")
                }
                .buttonStyle(GhostButtonStyle(tint: .secondary))
            }
        }
        .padding(.top, 1)
    }
}

struct MenuBarLabel: View {
    @ObservedObject var keeper: PowerKeeper

    var body: some View {
        if keeper.isActive {
            HStack(spacing: 4) {
                Image(systemName: "bolt.fill")
                Text(keeper.elapsedText)
                    .monospacedDigit()
            }
        } else {
            Image(systemName: "bolt.slash")
        }
    }
}
