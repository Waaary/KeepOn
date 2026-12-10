import SwiftUI
import AppKit

@main
struct KeepOnApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var keeper = PowerKeeper.shared
    private let settings = AppSettings.shared

    init() {
        if CommandLine.arguments.contains("--selftest") {
            SelfTest.run()
        }
        if CommandLine.arguments.contains("--powertest") {
            SelfTest.powerToggle()
        }
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView()
                .environmentObject(keeper)
                .environmentObject(settings)
        } label: {
            MenuBarLabel(keeper: keeper)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(keeper)
                .environmentObject(settings)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = PowerKeeper.shared

        let args = CommandLine.arguments
        if args.contains("--preview") {
            NSApp.activate(ignoringOtherApps: true)
            PreviewWindow.showPanel(startTimer: true)
            return
        }
        if args.contains("--preview-settings") {
            NSApp.activate(ignoringOtherApps: true)
            if let tabArg = args.first(where: { $0.hasPrefix("--tab=") }),
               let value = Int(tabArg.replacingOccurrences(of: "--tab=", with: "")) {
                PreviewState.tab = value
            }
            PreviewWindow.showSettings()
            return
        }

        if !UserDefaults.standard.bool(forKey: "keepon.didWelcome") {
            UserDefaults.standard.set(true, forKey: "keepon.didWelcome")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                self.showWelcome()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        PowerKeeper.shared.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func showWelcome() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "KeepOn 已经在菜单栏待命"
        alert.informativeText = """
        点菜单栏那个闪电图标就能看到计时面板。

        默认只拦「空闲睡眠」，不动系统休眠设置；要用合盖保活，先去「设置 → 授权」完成一次系统授权。
        """
        alert.addButton(withTitle: "知道了")
        alert.alertStyle = .informational
        alert.runModal()
    }
}
