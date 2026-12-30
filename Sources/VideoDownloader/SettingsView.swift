import AppKit
import DownloaderCore
import SwiftUI

struct SettingsView: View {
    @Environment(DownloadStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @State private var versions: [Toolset.Tool: String] = [:]

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                FolderPicker()
                Picker("同時下載", selection: $settings.parallelDownloads) {
                    ForEach(1...5, id: \.self) { Text("\($0) 個").tag($0) }
                }
                .onChange(of: settings.parallelDownloads) { store.settingsChanged() }
            }
            Section("選單列") {
                Toggle("在選單列顯示", isOn: $settings.showsMenuBarIcon)
                Toggle("自動帶入剪貼簿的連結", isOn: $settings.offersClipboardLink)
                    .disabled(!settings.showsMenuBarIcon)
            }
            Section {
                Picker("影片編碼", selection: $settings.codec) {
                    ForEach(VideoCodecPolicy.allCases) { Text($0.label).tag($0) }
                }
            } footer: {
                Text(settings.codec == .h264 ? "其他編碼的影片會用 ffmpeg 轉成 H.264，QuickTime 和手機都能播放" : "不轉檔，部分影片無法用 QuickTime 播放")
            }
            Section {
                Picker("使用瀏覽器的登入狀態", selection: $settings.cookies) {
                    ForEach(CookieSource.allCases.filter(isInstalled)) { Text($0.label).tag($0) }
                }
            } footer: {
                Text("下載需要登入才能看的影片時使用")
            }
            Section("工具") {
                switch store.tools {
                case .ready(let tools):
                    LabeledContent("yt-dlp", value: versions[.ytdlp] ?? "")
                        .help(tools.ytdlp.path(percentEncoded: false))
                    LabeledContent("ffmpeg", value: versions[.ffmpeg] ?? "")
                        .help(tools.ffmpeg.path(percentEncoded: false))
                case .checking:
                    ProgressView().controlSize(.small)
                case .missing(let missing):
                    LabeledContent("找不到 \(missing.map(\.rawValue).joined(separator: "、"))") {
                        Button("重新檢查") { Task { await store.locateTools() } }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .task(id: store.tools) {
            guard case .ready(let tools) = store.tools else { return }
            async let ytdlp = tools.version(of: .ytdlp)
            async let ffmpeg = tools.version(of: .ffmpeg)
            versions = [.ytdlp: await ytdlp ?? "", .ffmpeg: await ffmpeg ?? ""]
        }
    }

    private func isInstalled(_ source: CookieSource) -> Bool {
        guard let id = source.bundleID, source != settings.cookies else { return true }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil
    }
}
