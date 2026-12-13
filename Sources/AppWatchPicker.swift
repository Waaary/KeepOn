import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct AppWatchPicker: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var keeper: PowerKeeper
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var installed: [AppWatcher.Installed] = []
    @State private var running: [AppWatcher.Running] = []
    @State private var loading = true
    @State private var fileError: String?

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("按 APP 保活").font(.headline)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索 App", text: $search).textFieldStyle(.plain)
                if !search.isEmpty {
                    Button("清除搜索", systemImage: "xmark.circle.fill") { search = "" }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).help("清除搜索")
                }
            }.padding(6).background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            appList.frame(height: 300)
            Divider()
            if let fileError { Text(fileError).font(.caption).foregroundStyle(.secondary) }
            HStack {
                Button("选择其他 App…") { selectFiles() }
                Spacer()
                Text("已启用 \(settings.watchedApps.filter(\.enabled).count) 个")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14).frame(width: 324)
        .onExitCommand { dismiss() }
        .task {
            running = AppWatcher.runningApps()
            let scan = Task.detached(priority: .userInitiated) { AppWatcher.installedApps() }
            installed = await withTaskCancellationHandler { await scan.value } onCancel: { scan.cancel() }
            loading = false
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            running = AppWatcher.runningApps()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            running = AppWatcher.runningApps()
        }
    }

    private var appList: some View {
        let watched = Set(settings.watchedApps.map(\.bundleID))
        let live = Set(running.map(\.id))
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches: (String, String) -> Bool = { name, id in
            query.isEmpty || name.localizedStandardContains(query) || id.localizedStandardContains(query)
        }
        let rules = settings.watchedApps.filter { matches($0.name, $0.id) }
        let open = running.filter { !watched.contains($0.id) && matches($0.name, $0.id) }
        let others = installed.filter { !watched.contains($0.id) && !live.contains($0.id) && matches($0.name, $0.id) }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                if !rules.isEmpty {
                    heading("已添加")
                    ForEach(rules) { rule in
                        HStack {
                            appLabel(rule.name, icon: AppWatcher.icon(for: rule.id),
                                     detail: !rule.enabled ? "已停用" : AppWatcher.isRunning(rule.id) ? "运行中" : "等待启动")
                            Spacer()
                            Toggle("为 \(rule.name) 启用保活", isOn: Binding(get: { rule.enabled }, set: { _ in
                                settings.toggleWatched(bundleID: rule.id)
                                keeper.evaluateAppWatch()
                            })).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            Button("移除 \(rule.name)", systemImage: "minus.circle") {
                                settings.removeWatched(bundleID: rule.id)
                                keeper.evaluateAppWatch()
                            }.labelStyle(.iconOnly).buttonStyle(.borderless).help("移除 \(rule.name)")
                        }
                    }
                }
                if !open.isEmpty {
                    heading("正在运行")
                    ForEach(open) { app in candidate(app.id, app.name, icon: app.icon) }
                }
                if loading { ProgressView().controlSize(.small).frame(maxWidth: .infinity) }
                if !others.isEmpty {
                    heading("已安装")
                    ForEach(others) { app in
                        candidate(app.id, app.name, icon: NSWorkspace.shared.icon(forFile: app.url.path))
                    }
                } else if !loading && open.isEmpty && rules.isEmpty {
                    Text("没有匹配的 App").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 50)
                }
            }.padding(.trailing, 6)
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
    }

    private func appLabel(_ name: String, icon: NSImage?, detail: String? = nil) -> some View {
        HStack(spacing: 8) {
            (icon.map { Image(nsImage: $0) } ?? Image(systemName: "app"))
                .resizable().frame(width: 26, height: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).lineLimit(1).truncationMode(.middle)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    private func candidate(_ id: String, _ name: String, icon: NSImage?) -> some View {
        Button {
            settings.addWatched(bundleID: id, name: name)
            keeper.evaluateAppWatch()
        } label: {
            HStack {
                appLabel(name, icon: icon)
                Spacer()
                Image(systemName: "plus.circle").foregroundStyle(Color.accentColor)
            }.frame(height: 30).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("添加 \(name)").help("添加 \(name)（\(id)）")
    }

    private func selectFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "添加"
        guard panel.runModal() == .OK else { return }
        fileError = nil
        for url in panel.urls {
            guard let app = AppWatcher.info(at: url), app.id != Bundle.main.bundleIdentifier else {
                fileError = "无法添加 \(url.lastPathComponent)"
                continue
            }
            settings.addWatched(bundleID: app.id, name: app.name)
        }
        keeper.evaluateAppWatch()
    }
}
