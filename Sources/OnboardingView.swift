import SwiftUI
import AppKit

/// 首次启动的多级引导。
/// 一条原则：一页只讲一件事，一个图 + 一句标题 + 一句说明，长的解释都砍掉。
struct OnboardingView: View {
    @EnvironmentObject private var keeper: PowerKeeper
    @EnvironmentObject private var settings: AppSettings

    var onFinish: () -> Void

    @State private var step = PreviewState.onboardStep
    @State private var authorizing = false
    @State private var authorizationFailed = false
    @State private var candidates: [AppWatcher.Running] = []

    private let total = 6

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ZStack {
                switch step {
                case 0: welcome
                case 1: flow
                case 2: duration
                case 3: lidPrivacy
                case 4: appWatch
                default: authorize
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .padding(.horizontal, 44)
            bottomBar
        }
        .frame(width: 640, height: 500)
        .onAppear { candidates = AppWatcher.runningApps() }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - 顶栏

    private var topBar: some View {
        HStack(spacing: 8) {
            BrandMark(size: 20)
            Text("KeepOn")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer()
            Button("跳过") { onFinish() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
    }

    // MARK: - 第 1 页：它是什么

    private var welcome: some View {
        VStack(spacing: 22) {
            BrandMark(size: 104)
            VStack(spacing: 8) {
                Text("让 Mac 在任务期间保持唤醒")
                    .font(.system(size: 25, weight: .bold))
                Text("从菜单栏闪电图标开始。普通保活无需授权，不会阻止合盖睡眠。")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 第 2 页：怎么用

    private var flow: some View {
        VStack(spacing: 26) {
            VStack(spacing: 7) {
                Text("需要合盖运行？")
                    .font(.system(size: 25, weight: .bold))
                Text("完成授权后接入电源，开启合盖保活。确认面板显示合盖保活后再合盖。")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                glyph("powerplug", "接入电源")
                arrow
                glyph("laptopcomputer", "开启合盖保活")
                arrow
                glyph("timer", "选择时长并开始")
            }
        }
    }

    private var arrow: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.quaternary)
    }

    private func glyph(_ symbol: String, _ label: String, active: Bool = true) -> some View {
        VStack(spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(active ? Theme.teal.opacity(0.10) : Color.primary.opacity(0.04))
                Image(systemName: symbol)
                    .font(.system(size: 30, weight: .regular))
                    .foregroundStyle(active ? Theme.teal : Color.secondary)
            }
            .frame(width: 92, height: 92)
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(active ? Theme.teal.opacity(0.28) : Color.primary.opacity(0.06), lineWidth: 1)
            )
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(active ? Color.primary : Color.secondary)
        }
    }

    // MARK: - 第 3 页：默认时长

    private var duration: some View {
        VStack(spacing: 22) {
            VStack(spacing: 7) {
                Text("默认保多久？")
                    .font(.system(size: 25, weight: .bold))
                Text("选一个，之后随时能改")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                durationCard(0, "∞", "不限")
                durationCard(7200, "2h", "两小时")
                durationCard(14400, "4h", "四小时")
                durationCard(28800, "8h", "跑一夜")
            }
            HStack(spacing: 6) {
                Image(systemName: "thermometer.medium")
                    .font(.system(size: 10))
                Text("过热或电量过低，照样立刻放开")
                    .font(.system(size: 11))
            }
            .foregroundStyle(.tertiary)
        }
    }

    private func durationCard(_ seconds: Int, _ big: String, _ caption: String) -> some View {
        let selected = settings.defaultSeconds == seconds
        return Button {
            settings.defaultSeconds = seconds
        } label: {
            VStack(spacing: 5) {
                Text(big)
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                Text(caption)
                    .font(.system(size: 11))
                    .foregroundStyle(selected ? Theme.teal.opacity(0.9) : Color.secondary)
            }
            .frame(width: 104, height: 78)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(selected ? Theme.teal.opacity(0.12) : Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(selected ? Theme.teal.opacity(0.7) : Color.primary.opacity(0.07),
                                  lineWidth: selected ? 1.6 : 1)
            )
            .foregroundStyle(selected ? Theme.teal : Color.primary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 第 4 页：合盖后锁不锁

    private var lidPrivacy: some View {
        VStack(spacing: 22) {
            VStack(spacing: 7) {
                Text("合盖后要锁屏吗")
                    .font(.system(size: 25, weight: .bold))
                Text("默认锁上，开盖要密码")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 14) {
                choiceTile(
                    symbol: "lock.fill",
                    title: "锁屏 + 熄屏",
                    caption: "别人开盖看不到",
                    selected: settings.lockOnLid
                ) { settings.lockOnLid = true }

                choiceTile(
                    symbol: "moon.zzz.fill",
                    title: "只熄屏",
                    caption: "开盖直接回桌面",
                    selected: !settings.lockOnLid
                ) { settings.lockOnLid = false }
            }
            Text("任务、网络、后台进程都不受影响")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
    }

    private func choiceTile(
        symbol: String,
        title: String,
        caption: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 30))
                    .foregroundStyle(selected ? Theme.teal : Color.secondary)
                    .frame(height: 34)
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                Text(caption)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 172, height: 132)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(selected ? Theme.teal.opacity(0.10) : Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(selected ? Theme.teal.opacity(0.65) : Color.primary.opacity(0.06),
                                  lineWidth: selected ? 1.6 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 第 5 页：按 App

    private var appWatch: some View {
        VStack(spacing: 20) {
            VStack(spacing: 7) {
                Text("这些 App 开着就保活")
                    .font(.system(size: 25, weight: .bold))
                Text("退出就放开，可以多选")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            if candidates.isEmpty {
                Text("现在没读到前台 App，之后在设置里加")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .frame(height: 132)
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(chunks(of: Array(candidates.prefix(6)), size: 3).enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 8) {
                            ForEach(row) { item in
                                candidateChip(item)
                            }
                            if row.count < 3 {
                                ForEach(0..<(3 - row.count), id: \.self) { _ in
                                    Color.clear
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 1)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: 460)
            }
        }
    }

    private func chunks(of items: [AppWatcher.Running], size: Int) -> [[AppWatcher.Running]] {
        stride(from: 0, to: items.count, by: size).map {
            Array(items[$0..<min($0 + size, items.count)])
        }
    }

    private func candidateChip(_ item: AppWatcher.Running) -> some View {
        let selected = settings.isWatched(item.bundleID)
        return Button {
            if selected {
                settings.removeWatched(bundleID: item.bundleID)
            } else {
                settings.addWatched(bundleID: item.bundleID, name: item.name)
            }
        } label: {
            HStack(spacing: 7) {
                if let icon = item.icon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 20, height: 20)
                }
                Text(item.name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 2)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 12))
                    .foregroundStyle(selected ? Theme.teal : Color.secondary.opacity(0.4))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(selected ? Theme.teal.opacity(0.10) : Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(selected ? Theme.teal.opacity(0.55) : Color.primary.opacity(0.06),
                                  lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 第 6 页：授权

    private var authorize: some View {
        VStack(spacing: 22) {
            VStack(spacing: 7) {
                Text("合盖保活授权（可选）")
                    .font(.system(size: 25, weight: .bold))
                Text("授权后，当前账户可免密开关系统睡眠。可随时在设置中撤销。")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(keeper.privilegeGranted ? Theme.teal.opacity(0.12) : Color.primary.opacity(0.05))
                        .frame(width: 76, height: 76)
                    Image(systemName: keeper.privilegeGranted ? "checkmark" : "key.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(keeper.privilegeGranted ? Theme.teal : Color.secondary)
                }

                Text("pmset -a disablesleep 0|1")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )

                if keeper.privilegeGranted {
                    Text("已完成")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.teal)
                } else {
                    Button {
                        authorizing = true
                        authorizationFailed = !Privilege.install()
                        keeper.refreshAll()
                        authorizing = false
                    } label: {
                        Text(authorizing ? "等系统弹窗…" : "去授权")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 128)
                            .padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(AnyShapeStyle(Theme.gradient))
                            )
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .disabled(authorizing)
                    if authorizationFailed { Text("授权未完成，仍可使用普通保活。") }
                }
            }
        }
    }

    // MARK: - 底栏

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(.easeOut(duration: 0.16)) { step = max(0, step - 1) }
            } label: {
                Text("上一步")
                    .font(.system(size: 12.5))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color.primary.opacity(step > 0 ? 0.06 : 0))
                    )
            }
            .buttonStyle(.plain)
            .disabled(step == 0)
            .opacity(step == 0 ? 0 : 1)

            Spacer()

            HStack(spacing: 5) {
                ForEach(0..<total, id: \.self) { index in
                    Capsule()
                        .fill(index == step ? Theme.teal : Color.primary.opacity(0.15))
                        .frame(width: index == step ? 14 : 5, height: 5)
                        .animation(.easeOut(duration: 0.18), value: step)
                }
            }

            .accessibilityElement(children: .ignore)
            .accessibilityLabel("第 \(step + 1) 步，共 \(total) 步")
            Spacer()

            Button {
                if step < total - 1 {
                    withAnimation(.easeOut(duration: 0.16)) { step += 1 }
                } else {
                    onFinish()
                }
            } label: {
                Text(step < total - 1 ? "下一步" : "开始使用")
                    .font(.system(size: 12.5, weight: .semibold))
                    .frame(minWidth: 78)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(AnyShapeStyle(Theme.gradient))
                    )
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: [])
        }
        .padding(.horizontal, 30)
        .padding(.bottom, 22)
    }
}

/// 引导窗口的持有者。首次启动、或用户在设置里点「重新查看」时弹出。
@MainActor
enum OnboardingWindow {

    static let doneKey = "keepon.didOnboarding"

    private static var window: NSWindow?
    private static var delegate: WindowDelegate?

    static var hasSeen: Bool {
        UserDefaults.standard.bool(forKey: doneKey)
    }

    static func showIfNeeded() {
        guard !hasSeen else { return }
        show()
    }

    static func show(force: Bool = false) {
        if !force && hasSeen { return }
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = OnboardingView(onFinish: { finish() })
            .environmentObject(PowerKeeper.shared)
            .environmentObject(AppSettings.shared)

        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(x: 0, y: 0, width: 640, height: 500)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 500),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "KeepOn 引导"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.contentView = hosting
        window.isReleasedWhenClosed = false
        window.center()

        let delegate = WindowDelegate()
        window.delegate = delegate
        self.delegate = delegate
        self.window = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        print("preview window: onboarding number=\(window.windowNumber) size=640x500")
        fflush(stdout)
    }

    static func finish() {
        UserDefaults.standard.set(true, forKey: doneKey)
        close()
    }

    static func close() {
        window?.orderOut(nil)
        window = nil
        delegate = nil
    }

    private final class WindowDelegate: NSObject, NSWindowDelegate {
        func windowWillClose(_ notification: Notification) {
            // 直接关窗也算看过，避免每次启动都弹出来
            UserDefaults.standard.set(true, forKey: OnboardingWindow.doneKey)
            OnboardingWindow.window = nil
            OnboardingWindow.delegate = nil
        }
    }
}
