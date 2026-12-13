import SwiftUI
import AppKit

/// 开发用：把面板/设置页放进普通窗口，方便截图和像素级检查。
/// 用法：KeepOn --preview  /  KeepOn --preview-settings
@MainActor
/// 预览时想直接落到哪个设置分页
enum PreviewState {
    static var tab = 0
    static var onboardStep = 0
    static var showCandidates = false
}

@MainActor
enum PreviewWindow {

    private static var windows: [NSWindow] = []

    static func showPanel(startTimer: Bool) {
        let keeper = PowerKeeper.shared
        if startTimer { keeper.start(lid: false) }

        let view = PanelView()
            .environmentObject(keeper)
            .environmentObject(AppSettings.shared)
            .background(Color(nsColor: .windowBackgroundColor))

        present(view, title: "KeepOn 面板")
    }

    static func showSettings() {
        AppSettings.shared.selectedTab = PreviewState.tab
        let view = SettingsView()
            .environmentObject(PowerKeeper.shared)
            .environmentObject(AppSettings.shared)

        present(view, title: "KeepOn 设置")
    }

    private static func present<Content: View>(_ view: Content, title: String) {
        let hosting = NSHostingView(rootView: view)
        let size = hosting.fittingSize
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .fullSizeContentView, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.contentView = hosting
        window.level = .floating
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        windows.append(window)
        print("preview window: \(title) number=\(window.windowNumber) size=\(Int(size.width))x\(Int(size.height))")
        fflush(stdout)
    }
}
