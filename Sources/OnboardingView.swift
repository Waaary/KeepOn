import SwiftUI
import AppKit

struct LoginToggle: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Toggle("登录时自动启动 KeepOn", isOn: Binding(
            get: { settings.launchAtLogin }, set: settings.setLaunchAtLogin
        ))
        if settings.loginChangeFailed {
            Text("未能更新登录项，请在系统设置中检查登录项权限。")
                .font(.caption).foregroundStyle(.red)
        }
    }
}

struct OnboardingView: View {
    @EnvironmentObject private var keeper: PowerKeeper
    @EnvironmentObject private var settings: AppSettings
    var onFinish: () -> Void

    @State private var step = min(2, max(0, PreviewState.onboardStep))
    @State private var authorizing = false
    @State private var authorizationFailed = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                BrandMark(size: 22).accessibilityHidden(true)
                Text("KeepOn").font(.headline)
                Spacer()
                Text("第 \(step + 1) 步，共 3 步").font(.callout).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 28).padding(.top, 30)
            Group {
                switch step {
                case 0: welcome
                case 1: preferences
                default: authorization
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 48)
            Divider()
            HStack(spacing: 12) {
                if step > 0 { Button("上一步") { step -= 1 } }
                Spacer()
                if step < 2 {
                    Button("跳过引导", action: onFinish).keyboardShortcut(.cancelAction)
                    Button("下一步") { step += 1 }.keyboardShortcut(.defaultAction)
                } else if keeper.hasLid && !keeper.privilegeGranted {
                    Button("暂不授权", action: onFinish).keyboardShortcut(.cancelAction)
                    Button(authorizing ? "等待授权…" : "授权合盖保活…", action: requestPermission)
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("完成", action: onFinish).keyboardShortcut(.defaultAction)
                }
            }
            .controlSize(.large).disabled(authorizing)
            .padding(.horizontal, 28).padding(.vertical, 18)
        }
        .frame(width: 640, height: 500)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { keeper.refreshAll() }
    }

    private var welcome: some View {
        VStack(spacing: 16) {
            BrandMark(size: 84).accessibilityHidden(true)
            Text(keeper.hasLid ? "合上 Mac，任务继续运行" : "让 Mac 在任务期间保持唤醒")
                .font(.title.bold())
            Text("KeepOn 是一款 Mac 菜单栏工具。它可以防止系统睡眠中断 Agent 任务、文件下载和长时间运行的应用。")
                .frame(maxWidth: 400)
            Text(keeper.hasLid ? "从菜单栏闪电图标开始保活。合盖时默认锁屏并熄屏，使用电池也能继续运行。" : "从菜单栏闪电图标选择保活时长，到期后恢复正常睡眠。")
                .foregroundStyle(.secondary).frame(maxWidth: 400)
        }
        .multilineTextAlignment(.center).lineSpacing(3)
    }

    private var preferences: some View {
        VStack(spacing: 15) {
            Text("常用设置").font(.title.bold())
            VStack(spacing: 10) {
                LoginToggle()
                if keeper.hasLid {
                    Toggle("默认开启合盖保活", isOn: $settings.lidModeDefault)
                    Toggle("合盖时锁定屏幕", isOn: $settings.lockOnLid)
                }
                Toggle("保活时保持显示器常亮", isOn: $settings.preventDisplaySleep)
                Toggle("Agent 运行时自动保活", isOn: $settings.autoStart)
                    .help("需要配置 keepon-hook 才能检测 Agent 任务")
                Toggle("下载时自动保活", isOn: $settings.downloadWatch)
                Divider()
                HStack {
                    Text("默认保活时长")
                    Spacer()
                    Picker("默认保活时长", selection: $settings.defaultSeconds) {
                        Text("不限").tag(0)
                        ForEach(SettingsView.durationPresets, id: \.self) { value in
                            Text(AppSettings.durationText(value)).tag(value)
                        }
                        if settings.defaultSeconds > 0 && !SettingsView.durationPresets.contains(settings.defaultSeconds) {
                            Text(AppSettings.durationText(settings.defaultSeconds)).tag(settings.defaultSeconds)
                        }
                    }.labelsHidden().frame(width: 165)
                }
            }
            .toggleStyle(.switch).frame(width: 390)
        }
    }

    private var authorization: some View {
        VStack(spacing: 15) {
            Image(systemName: !keeper.hasLid || keeper.privilegeGranted ? "checkmark.seal.fill" : "lock.shield")
                .font(.system(size: 52)).foregroundStyle(Color.accentColor)
            if !keeper.hasLid {
                Text("设置完成").font(.title.bold())
                Text("此 Mac 无需合盖授权。可从菜单栏开始普通保活。")
            } else if keeper.privilegeGranted {
                Text("已授权合盖保活").font(.title.bold())
                Text("从菜单栏闪电图标开始保活，确认显示「合盖保活」后即可合盖。")
                Text("可在「设置 → 授权」中撤销。").foregroundStyle(.secondary)
            } else {
                Text("允许 KeepOn 在合盖时保持唤醒").font(.title.bold())
                Text("合盖保活需要临时关闭系统睡眠。macOS 会请求管理员确认，授权后当前账户可免密开关系统睡眠。")
                Text("普通保活无需授权。可随时在「设置 → 授权」中授权或撤销。")
                    .foregroundStyle(.secondary)
                if authorizationFailed { Text("授权未完成，可以重试或暂时跳过。").foregroundStyle(.red) }
            }
        }
        .multilineTextAlignment(.center).lineSpacing(3).frame(maxWidth: 430)
    }

    private func requestPermission() {
        guard !authorizing else { return }
        authorizing = true
        authorizationFailed = false
        Task { @MainActor in
            let granted = await Task.detached { Privilege.install() }.value
            keeper.refreshAll()
            authorizationFailed = !granted || !keeper.privilegeGranted
            authorizing = false
        }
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
