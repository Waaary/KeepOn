import SwiftUI
import AppKit

struct PanelView: View {
    @EnvironmentObject private var keeper: PowerKeeper
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let banner = keeper.banner {
                bannerView(banner)
            }
            timerBlock
            metricsCard
            actionButton
            lidRow
            agentRow
            footer
        }
        .padding(14)
        .frame(width: Theme.panelWidth)
        .onAppear { keeper.refreshAll() }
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
            Text(keeper.isActive ? "本次已保持唤醒" : "点下面的按钮开始")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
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

    // MARK: - 主按钮

    private var actionButton: some View {
        Group {
            if keeper.isActive {
                Button {
                    keeper.stop(reason: "手动关闭")
                } label: {
                    Text("结束保活")
                }
                .buttonStyle(PrimaryButtonStyle(enabled: false))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Theme.danger.opacity(0.35), lineWidth: 1)
                )
            } else {
                Button {
                    keeper.start(lid: settings.lidModeDefault && keeper.privilegeGranted)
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
        return "接电源 · 电量 ≥ \(Int(settings.minBattery))% · 到时自动放开"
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
