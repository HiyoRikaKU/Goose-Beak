import AppKit
import SwiftUI

@main
struct VideoDownloaderApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var settings: AppSettings
    @State private var store: DownloadStore
    @State private var clipboard = ClipboardLink()

    init() {
        #if DEBUG
        if Demo.isRequested { Demo.prepare() }
        #endif
        let settings = AppSettings(defaults: AppPaths.defaults)
        let store = DownloadStore(settings: settings, workRoot: AppPaths.work)
        _settings = State(initialValue: settings)
        _store = State(initialValue: store)
        AppDelegate.store = store
        #if DEBUG
        if Demo.isRequested { Demo.run(store) }
        #endif
    }

    var body: some Scene {
        Window("鵝嘴", id: "main") {
            MainView()
                .environment(store)
                .environment(settings)
        }
        .defaultSize(width: 920, height: 640)
        .windowToolbarStyle(.unified)
        .commands { AppCommands(store: store) }

        Settings {
            SettingsView()
                .environment(store)
                .environment(settings)
        }

        MenuBarExtra(isInserted: Bindable(settings).showsMenuBarIcon) {
            MenuBarPanel(clipboard: clipboard)
                .environment(store)
                .environment(settings)
        } label: {
            MenuBarLabel(store: store)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var store: DownloadStore?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // 選單列還在，或還有下載在跑時，關視窗不結束 app
        guard let store = AppDelegate.store else { return true }
        return !store.settings.showsMenuBarIcon && store.isIdle
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let store = AppDelegate.store, !store.isIdle else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "還有 \(store.activeCount) 個下載正在進行"
        alert.informativeText = "結束後這些下載會停止"
        alert.addButton(withTitle: "結束")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        store.stopAll()
        // 等 yt-dlp 和 ffmpeg 收掉再離開，最多 5 秒
        Task {
            for _ in 0..<50 where !store.isIdle { try? await Task.sleep(for: .milliseconds(100)) }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
