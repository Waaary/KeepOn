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
        if CommandLine.arguments.contains("--locktest") {
            SelfTest.lockTest()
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
        if args.contains("--demo") {
            // 只为截图：临时塞一条规则和 1 小时 2 分 5 秒的默认时长，截完由外部清掉
            let settings = AppSettings.shared
            settings.defaultSeconds = 3725
            if let app = AppWatcher.runningApps().first {
                settings.addWatched(bundleID: app.bundleID, name: app.name)
            }
        }
        if args.contains("--preview") {
            NSApp.activate(ignoringOtherApps: true)
            PreviewWindow.showPanel(startTimer: !args.contains("--idle"))
            return
        }
        if args.contains("--preview-onboarding") {
            NSApp.activate(ignoringOtherApps: true)
            if let stepArg = args.first(where: { $0.hasPrefix("--onboard-step=") }),
               let value = Int(stepArg.replacingOccurrences(of: "--onboard-step=", with: "")) {
                PreviewState.onboardStep = value
            }
            OnboardingWindow.show(force: true)
            return
        }
        if args.contains("--preview-settings") {
            NSApp.activate(ignoringOtherApps: true)
            if let tabArg = args.first(where: { $0.hasPrefix("--tab=") }),
               let value = Int(tabArg.replacingOccurrences(of: "--tab=", with: "")) {
                PreviewState.tab = value
            }
            PreviewState.showCandidates = args.contains("--candidates")
            PreviewWindow.showSettings()
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            OnboardingWindow.showIfNeeded()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        PowerKeeper.shared.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
