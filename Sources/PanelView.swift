import SwiftUI
import AppKit

struct PanelView: View {
    @EnvironmentObject private var keeper: PowerKeeper
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.openSettings) private var openSettings

    @State private var hours = 0
    @State private var minutes = 0
    @State private var seconds = 0
    @State private var loaded = false

    private var totalSeconds: Int { hours * 3600 + minutes * 60 + seconds }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let banner = keeper.banner {
                bannerView(banner)
            }
            timerBlock
            metricsCard
            durationCard
            actionButton
            lidRow
            appWatchRow
            agentRow
            footer
        }
        .padding(14)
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
            BrandMark(size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text("KeepOn")
                    .font(.system(size: 14, weight: .semibold))
                Text(keeper.isActive ? keeper.mode.title : "待机中")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            StatusPill(active: keeper.isActive, text: keeper.isActive ? "运行中" : "未开启")
        }
    }

    private func bannerView(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(Theme.warn)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Theme.warn.opacity(0.12))
        )
    }

    // MARK: - 计时

    private var timerBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(keeper.isActive ? keeper.elapsedText : "00:00")
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(
                    keeper.isActive
                        ? AnyShapeStyle(Theme.gradient)
                        : AnyShapeStyle(Color.secondary.opacity(0.55))
                )
            Text(timerCaption)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private var timerCaption: String {
        guard keeper.isActive else { return "点下面的按钮开始" }
        if let remaining = keeper.remainingText {
            return "本次已保持唤醒 · 还剩 \(remaining)"
        }
        return "本次已保持唤醒 · 不限时"
    }

    // MARK: - 三个指标

    private var metricsCard: some View {
        Card {
            HStack(spacing: 10) {
                MetricCell(title: "距上次睡眠", value: keeper.sinceLastSleepText)
                Divider().frame(height: 24)
                MetricCell(title: "本次开机", value: keeper.uptimeText)
                Divider().frame(height: 24)
                MetricCell(
                    title: "曾被打断",
                    value: keeper.wasInterrupted ? "是" : "否",
                    highlight: keeper.wasInterrupted
                )
            }
        }
    }

    // MARK: - 本次时长

    private var durationCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Image(systemName: "timer")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.teal)
                    Text("本次时长")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Text(keeper.isActive ? keeper.limitText : AppSettings.durationText(totalSeconds))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(keeper.isActive ? Theme.teal : .secondary)
                }

                HStack(spacing: 5) {
                    ForEach(Self.presets, id: \.seconds) { preset in
                        presetChip(preset)
                    }
                }

                HStack(spacing: 8) {
                    unitStepper("时", value: $hours, range: 0...99)
                    unitStepper("分", value: $minutes, range: 0...59)
                    unitStepper("秒", value: $seconds, range: 0...59)
                }
                .disabled(keeper.isActive)
                .opacity(keeper.isActive ? 0.45 : 1)
            }
        }
    }

    private struct Preset: Identifiable {
        let title: String
        let seconds: Int
        var id: Int { seconds }
    }

    private static let presets: [Preset] = [
        Preset(title: "不限", seconds: 0),
        Preset(title: "30 分", seconds: 1800),
        Preset(title: "1 小时", seconds: 3600),
        Preset(title: "2 小时", seconds: 7200),
        Preset(title: "4 小时", seconds: 14400)
    ]

    private func presetChip(_ preset: Preset) -> some View {
        let selected = !keeper.isActive && totalSeconds == preset.seconds
        return Button {
            load(preset.seconds)
        } label: {
            Text(preset.title)
                .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(selected ? Theme.teal.opacity(0.16) : Color.primary.opacity(0.05))
                )
                .foregroundStyle(selected ? Theme.teal : Color.secondary)
        }
        .buttonStyle(.plain)
        .disabled(keeper.isActive)
    }

    private func unitStepper(_ unit: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        VStack(spacing: 3) {
            Text(unit)
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
            HStack(spacing: 4) {
                stepButton("minus") {
                    value.wrappedValue = max(range.lowerBound, value.wrappedValue - 1)
                }
                Text("\(value.wrappedValue)")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .frame(minWidth: 22)
                stepButton("plus") {
                    value.wrappedValue = min(range.upperBound, value.wrappedValue + 1)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }

    private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
                .background(Circle().fill(Color.primary.opacity(0.07)))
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
                        seconds: totalSeconds
                    )
                } label: {
                    Text(settings.lidModeDefault ? "开始保活（合盖）" : "开始保活")
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
    }

    // MARK: - 合盖开关

    private var lidRow: some View {
        Card {
            HStack(spacing: 9) {
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 13))
                    .foregroundStyle(keeper.privilegeGranted ? Theme.teal : Color.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text("合盖保活")
                            .font(.system(size: 12, weight: .medium))
                        if !keeper.privilegeGranted {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(lidHint)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Toggle("", isOn: lidBinding)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .disabled(!keeper.hasLid || !keeper.battery.isOnAC || !keeper.privilegeGranted)
            }
        }
    }

    private var lidHint: String {
        if !keeper.hasLid { return "这台机器没有屏幕盖" }
        if !keeper.privilegeGranted { return "先去「设置 → 授权」完成一次性授权" }
        if !keeper.battery.isOnAC { return "插上电源后才能开启" }
        if keeper.mode == .lid {
            return "合盖后\(settings.lockOnLid ? "锁屏并" : "")熄屏 · 任务不停"
        }
        let limit = keeper.isActive ? keeper.limitText : AppSettings.durationText(totalSeconds)
        return "接电源 · 电量 ≥ \(Int(settings.minBattery))% · \(limit)放开"
    }

    // MARK: - 按 App 保活

    @ViewBuilder
    private var appWatchRow: some View {
        if !settings.watchedApps.isEmpty {
            Card {
                HStack(spacing: 9) {
                    Image(systemName: "app.badge.checkmark")
                        .font(.system(size: 13))
                        .foregroundStyle(keeper.triggeredApps.isEmpty ? Color.secondary : Theme.teal)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("按 App 保活")
                            .font(.system(size: 12, weight: .medium))
                        Text(appWatchHint)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    Text("\(settings.watchedApps.filter(\.enabled).count) 条")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var appWatchHint: String {
        if keeper.triggeredApps.isEmpty {
            return "规则里的 App 都没在跑"
        }
        let names = keeper.triggeredApps.prefix(2).joined(separator: "、")
        let more = keeper.triggeredApps.count > 2 ? " 等 \(keeper.triggeredApps.count) 个" : ""
        return keeper.origin == .app ? "\(names)\(more) 在跑 · 已自动保活" : "\(names)\(more) 在跑"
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

    // MARK: - Agent 会话

    @ViewBuilder
    private var agentRow: some View {
        if !keeper.sessions.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: "正在跑的 Agent")
                ForEach(keeper.sessions.prefix(3)) { session in
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Theme.teal)
                            .frame(width: 5, height: 5)
                        Text(session.id)
                            .font(.system(size: 11, design: .monospaced))
                            .lineLimit(1)
                        Spacer()
                        Text(relative(session.updatedAt))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    // MARK: - 底部

    private var footer: some View {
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
