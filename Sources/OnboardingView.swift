import SwiftUI
import AppKit

/// 首次启动的多级引导。五步，最后一步收授权。
struct OnboardingView: View {
    @EnvironmentObject private var keeper: PowerKeeper
    @EnvironmentObject private var settings: AppSettings

    var onFinish: () -> Void

    @State private var step = PreviewState.onboardStep
    @State private var authorizing = false
    @State private var candidates: [AppWatcher.Running] = []

    private let total = 6

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ZStack {
                switch step {
                case 0: welcome
                case 1: scene
                case 2: duration
                case 3: lidPrivacy
                case 4: appWatch
                default: authorize
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, 40)
            .padding(.top, 6)
            bottomBar
        }
        .frame(width: 640, height: 500)
        .onAppear { candidates = AppWatcher.runningApps() }
        .background(
            LinearGradient(colors: [
                Color(nsColor: .windowBackgroundColor),
                Color(nsColor: .windowBackgroundColor).opacity(0.94)
            ], startPoint: .top, endPoint: .bottom)
        )
    }

    // MARK: - 顶栏

    private var topBar: some View {
        HStack(spacing: 8) {
            BrandMark(size: 22)
            Text("KeepOn 引导")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            Spacer()
            Text("\(step + 1) / \(total)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.tertiary)
            Button("跳过") { onFinish() }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.leading, 8)
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
    }

    // MARK: - 第 1 步 欢迎

    private var welcome: some View {
        VStack(spacing: 18) {
            Spacer()
            BrandMark(size: 76)
                .padding(.bottom, 4)
            Text("合上盖子，任务接着跑")
                .font(.system(size: 26, weight: .bold))
            Text("给长跑的 Agent 任务留一口气。\n它不做「永不睡眠」那种粗暴开关，只在你要的那段时间里开一扇门。")
                .font(.system(size: 13.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                miniTag("合盖保活", "laptopcomputer")
                miniTag("按 App 保活", "app.badge.checkmark")
                miniTag("随时放手", "shield.lefthalf.filled")
            }
            .padding(.top, 6)
            Spacer()
        }
    }

    private func miniTag(_ text: String, _ symbol: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 10))
            Text(text).font(.system(size: 11.5, weight: .medium))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
        .foregroundStyle(.secondary)
    }

    // MARK: - 第 2 步 场景

    private var scene: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer(minLength: 0)
            stepHead("它替你解决三件小事", "都是「人不在电脑前，但任务不能停」的场景。")
            HStack(spacing: 12) {
                infoCard("clock.badge.checkmark", "长任务跑到一半",
                         "数据清洗、批量生成、跑测试，人先去吃饭，回来后发现机器睡了、任务断了。")
                infoCard("lock.shield", "合盖就该断网吗",
                         "合盖不是断网，是系统入睡。拦住睡眠，Wi-Fi 和后台进程都还在。")
                infoCard("eye.slash", "内容不该亮着",
                         "合盖后屏幕还亮着，别人一眼能看到你在跑什么——这一点也一起解决。")
            }
            Spacer()
        }
        .padding(.top, 12)
    }

    private func infoCard(_ symbol: String, _ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 18))
                .foregroundStyle(Theme.teal)
            Text(title)
                .font(.system(size: 13, weight: .semibold))
            Text(body)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
    }

    // MARK: - 第 3 步 时长

    private var duration: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer(minLength: 0)
            stepHead("先定一个默认时长", "到点自动放开，避免忘记关。面板上随时能按 时/分/秒 临时改，之后也能在「设置 → 闸门」里改。")
            HStack(spacing: 10) {
                durationCard(seconds: 0, title: "不限", subtitle: "靠温度与电量兜底", recommended: true)
                durationCard(seconds: 7200, title: "2 小时", subtitle: "短任务够用")
                durationCard(seconds: 14400, title: "4 小时", subtitle: "半天量级")
                durationCard(seconds: 28800, title: "8 小时", subtitle: "整夜跑")
            }
            HStack(spacing: 8) {
                Image(systemName: "thermometer.medium")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.warn)
                Text("不管选哪个，机身过热或电量过低都会立刻放开——那两道闸门不给你关。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 2)
            Spacer()
        }
        .padding(.top, 12)
    }

    private func durationCard(seconds: Int, title: String, subtitle: String, recommended: Bool = false) -> some View {
        let selected = settings.defaultSeconds == seconds
        return Button {
            settings.defaultSeconds = seconds
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(title).font(.system(size: 15, weight: .semibold))
                    if recommended {
                        Text("推荐")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.teal.opacity(0.18)))
                            .foregroundStyle(Theme.teal)
                    }
                }
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(selected ? Theme.teal.opacity(0.10) : Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(selected ? Theme.teal.opacity(0.6) : Color.primary.opacity(0.08),
                                  lineWidth: selected ? 1.4 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 第 4 步 合盖后

    private var lidPrivacy: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer(minLength: 0)
            stepHead("合盖之后，屏幕怎么办", "这一步只影响「合盖保活」期间：灯灭掉、内容藏起来，任务照跑。")

            HStack(alignment: .center, spacing: 18) {
                VStack(alignment: .leading, spacing: 9) {
                    Toggle(isOn: $settings.lockOnLid) {
                        Text("合盖后锁定屏幕")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .toggleStyle(.switch)
                    .tint(Theme.teal)

                    Text(settings.lockOnLid
                         ? "开盖后需要输入密码才能回到桌面。默认开启，适合机器带出门、或桌边有别人的场景。"
                         : "只熄屏、不锁屏：屏幕黑掉，但开盖直接回到桌面。方便，但别人开盖就能看到内容。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: 380, alignment: .leading)

                Spacer(minLength: 0)

                VStack(spacing: 6) {
                    Image(systemName: settings.lockOnLid ? "lock.fill" : "moon.zzz.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(settings.lockOnLid ? Theme.teal : Color.secondary)
                    Text(settings.lockOnLid ? "已锁定" : "仅熄屏")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 4) {
                        Image(systemName: "laptopcomputer")
                            .font(.system(size: 9))
                        Text("盖子合上")
                            .font(.system(size: 9))
                    }
                    .foregroundStyle(.tertiary)
                }
                .frame(width: 104, height: 92)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color.primary.opacity(0.035))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
                )
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
            )

            Text("锁屏走的是系统自带的 login.framework 入口，不需要辅助功能权限；万一系统没响应，也会先把屏幕熄掉，不会把内容留在亮着的屏幕上。")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer()
        }
        .padding(.top, 12)
    }

    // MARK: - 第 5 步 按 App

    private var appWatch: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer(minLength: 0)
            stepHead("按 App 自动保活", "有些 App 一开就得守着——渲染、下载、训练。选中的 App 一启动就自动开始保活，全部退出后自动放开。")

            if candidates.isEmpty {
                Text("现在没有读到前台 App。之后可以在「设置 → 按 App」里添加。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 18)
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(chunks(of: Array(candidates.prefix(6)), size: 3).enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 8) {
                            ForEach(row) { item in
                                candidateChip(item)
                            }
                            if row.count < 3 {
                                ForEach(0..<(3 - row.count), id: \.self) { _ in
                                    // 占位用：Color.clear 会在垂直方向撑开，必须钉死高度
                                    Color.clear
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 1)
                                }
                            }
                        }
                    }
                }
            }

            Text("点一下选中，再点一下取消；没看到想要的，之后在「设置 → 按 App」里添加或删除。")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)

            Spacer()
        }
        .padding(.top, 12)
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
                    .foregroundStyle(selected ? Theme.teal : Color.secondary.opacity(0.5))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? Theme.teal.opacity(0.10) : Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? Theme.teal.opacity(0.55) : Color.primary.opacity(0.07),
                                  lineWidth: selected ? 1.3 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 第 6 步 授权

    private var authorize: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer(minLength: 0)
            stepHead("最后一步：一次授权", "合盖保活要临时关掉系统睡眠，这一步需要系统密码，只需要一次。")

            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(keeper.privilegeGranted ? Theme.teal.opacity(0.14) : Color.primary.opacity(0.06))
                        .frame(width: 44, height: 44)
                    Image(systemName: keeper.privilegeGranted ? "checkmark" : "key.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(keeper.privilegeGranted ? Theme.teal : Color.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(keeper.privilegeGranted ? "已完成授权" : "还没有授权")
                        .font(.system(size: 14, weight: .semibold))
                    Text(Privilege.sudoersPath)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !keeper.privilegeGranted {
                    Button {
                        authorizing = true
                        _ = Privilege.install()
                        keeper.refreshAll()
                        authorizing = false
                    } label: {
                        Text(authorizing ? "等待系统弹窗…" : "去授权")
                            .font(.system(size: 12.5, weight: .semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(AnyShapeStyle(Theme.gradient))
                            )
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .disabled(authorizing)
                }
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )

            Text("只放行一条命令：`pmset -a disablesleep 0|1`。写进 /private/etc/sudoers.d/keepon-<uid>，别的命令照旧要密码；卸载 App 前可以在设置里一键撤销。")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Text("也可以先跳过，等真正要合盖保活时再授权。")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)

            Spacer()
        }
        .padding(.top, 12)
    }

    // MARK: - 通用块

    private func stepHead(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 20, weight: .bold))
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 底栏

    private var bottomBar: some View {
        HStack(spacing: 12) {
            if step > 0 {
                Button {
                    withAnimation(.easeOut(duration: 0.16)) { step -= 1 }
                } label: {
                    Text("上一步")
                        .font(.system(size: 12.5))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                }
                .buttonStyle(.plain)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
            }

            Spacer()

            HStack(spacing: 5) {
                ForEach(0..<total, id: \.self) { index in
                    Capsule()
                        .fill(index == step ? Theme.teal : Color.primary.opacity(0.15))
                        .frame(width: index == step ? 14 : 5, height: 5)
                        .animation(.easeOut(duration: 0.18), value: step)
                }
            }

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
                    .frame(minWidth: 74)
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
