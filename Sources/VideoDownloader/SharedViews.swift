import AppKit
import DownloaderCore
import SwiftUI

struct Thumbnail: View {
    let job: DownloadJob

    var body: some View {
        RemoteThumbnail(key: job.link.key, url: job.info?.thumbnail, symbol: job.options.format.isAudio ? "music.note" : "film")
    }
}

/// 填滿外框的縮圖，讀不到時顯示圖示
struct RemoteThumbnail: View {
    let key: String
    let url: URL?
    let symbol: String
    @State private var image: NSImage?

    var body: some View {
        Rectangle()
            .fill(.quaternary)
            .overlay {
                if let image {
                    GeometryReader { area in
                        let scale = max(area.size.width / image.size.width, area.size.height / image.size.height)
                        let width = image.size.width * scale, height = image.size.height * scale
                        // 直式影片的主角多半在上半部，所以偏上裁切
                        Image(nsImage: image).resizable()
                            .frame(width: width, height: height)
                            .offset(x: (area.size.width - width) / 2, y: (area.size.height - height) * (height > width ? 0.25 : 0.5))
                    }
                } else {
                    Image(systemName: symbol).foregroundStyle(.tertiary)
                }
            }
            .clipped()
            .task(id: [key, url?.absoluteString ?? ""]) {
                image = await ThumbnailCache.shared.image(for: key, remote: url)
            }
            .accessibilityHidden(true)
    }
}

/// 進度圈加停止方塊，不知道進度時轉圈
struct ProgressRing: View {
    let fraction: Double?
    /// 等待中的項目不轉
    let isWaiting: Bool
    @State private var turning = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.35), lineWidth: 3.5)
            if let fraction {
                arc(to: fraction)
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.2), value: fraction)
            } else if !isWaiting {
                arc(to: 0.25)
                    .rotationEffect(.degrees(turning ? 360 : 0))
                    .animation(reduceMotion ? nil : .linear(duration: 1).repeatForever(autoreverses: false), value: turning)
                    .onAppear { turning = true }
            }
            RoundedRectangle(cornerRadius: 2.5).fill(.white).frame(width: 11, height: 11)
        }
        .frame(width: 36, height: 36)
        .padding(4)
        .contentShape(.circle)
    }

    private func arc(to end: Double) -> some View {
        Circle().trim(from: 0, to: end).stroke(.white, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
    }
}

struct FormatPicker: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Picker("格式", selection: $settings.format) {
            ForEach(MediaFormat.allCases) { Text($0.label).tag($0) }
        }
    }
}

struct QualityPicker: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Picker("畫質", selection: $settings.quality) {
            ForEach(Quality.allCases) { Text($0.label).tag($0) }
        }
        .disabled(settings.format.isAudio)
    }
}

/// 選擇儲存位置
struct FolderPicker: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        Picker("儲存位置", selection: selection) {
            Label {
                Text(settings.folderName)
            } icon: {
                Image(nsImage: icon)
            }
            .tag(settings.folder as URL?)
            Divider()
            if settings.folder.standardizedFileURL != URL.downloadsDirectory.standardizedFileURL {
                Text(FileManager.default.displayName(atPath: URL.downloadsDirectory.path)).tag(URL.downloadsDirectory as URL?)
            }
            Text("其他…").tag(nil as URL?)
        }
        .help(settings.folder.path(percentEncoded: false))
    }

    private var selection: Binding<URL?> {
        Binding { settings.folder } set: { choice in
            if let choice { settings.folder = choice } else { choose() }
        }
    }

    /// 選單列小視窗一失去焦點就會關閉，所以用獨立的選擇視窗，不掛在畫面上
    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = settings.folder
        panel.prompt = "選擇"
        NSApp.activate()
        panel.begin { [settings] response in
            if response == .OK, let folder = panel.url { settings.folder = folder }
        }
    }

    private var icon: NSImage {
        let image = NSWorkspace.shared.icon(forFile: settings.folder.path(percentEncoded: false))
        image.size = NSSize(width: 16, height: 16)
        return image
    }
}

/// 連結輸入欄，主視窗和選單列小視窗共用
struct LinkField: View {
    @Binding var text: String
    let submit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "link").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("連結", text: $text, prompt: Text("貼上 YouTube 或 Instagram 連結"))
                .textFieldStyle(.plain)
                .labelsHidden()
                .onSubmit(submit)
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(Color.primary.opacity(0.06), in: .capsule)
        .overlay { Capsule().strokeBorder(Color.primary.opacity(0.12)) }
    }
}

struct ProblemLabel: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor)
    }
}

extension View {
    /// 讓分段控制撐滿寬度，macOS 26 起要明講
    @ViewBuilder func fillingWidth() -> some View {
        if #available(macOS 26, *) { buttonSizing(.flexible) } else { self }
    }

    /// macOS 26 用 Liquid Glass，較舊的系統用一般的毛玻璃
    @ViewBuilder func floatingGlass() -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular, in: .capsule)
        } else {
            background(.regularMaterial, in: .capsule)
                .overlay { Capsule().strokeBorder(.separator) }
                .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
        }
    }
}
