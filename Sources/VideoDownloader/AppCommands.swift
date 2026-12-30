import AppKit
import SwiftUI

struct AppCommands: Commands {
    let store: DownloadStore

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("貼上連結並下載") { store.addFromPasteboard() }
                .keyboardShortcut("v", modifiers: [.command, .shift])
            Divider()
            Button("打開儲存位置") { store.openFolder() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            Button("清除已結束的項目") { store.removeSettled() }
                .keyboardShortcut("k")
                .disabled(!store.hasSettledJobs)
        }
        CommandGroup(replacing: .help) {}
    }
}

extension DownloadStore {
    func addFromPasteboard() {
        let text = NSPasteboard.general.string(forType: .string) ?? ""
        if add(text) != nil { NSSound.beep() }
    }
}
