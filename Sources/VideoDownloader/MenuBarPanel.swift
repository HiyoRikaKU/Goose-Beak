import AppKit
import DownloaderCore
import SwiftUI

/// 選單列圖示，下載時外圈是整體進度
struct MenuBarLabel: View {
    let store: DownloadStore

    var body: some View {
        Image(nsImage: MenuBarIcon.image(fraction: store.overallFraction))
            .accessibilityLabel(store.activeCount > 0 ? "鵝嘴，\(store.activeCount) 個下載中" : "鵝嘴")
    }
}

/// 點選單列圖示打開的小視窗
struct MenuBarPanel: View {
    @Environment(DownloadStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.controlActiveState) private var activeState
    let clipboard: ClipboardLink

    private static let rowLimit = 4

    var body: some View {
        VStack(spacing: 0) {
            NewDownload(clipboard: clipboard)
                .padding(14)
            Divider()
            if !recent.isEmpty {
                VStack(spacing: 0) {
                    ForEach(recent) { PanelRow(job: $0) }
                }
                .padding(6)
                Divider()
            }
            HStack(spacing: 10) {
                FolderPicker().labelsHidden().fixedSize()
                Spacer(minLength: 0)
                Button("打開主視窗", systemImage: "macwindow") { bringForward { openWindow(id: "main") } }
                    .labelStyle(.titleAndIcon)
                Button("設定", systemImage: "gearshape") { bringForward { openSettings() } }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("設定")
            }
            .buttonBorderShape(.capsule)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .frame(width: 360)
        .task { await opened() }
        .onChange(of: activeState) { _, state in
            if state == .key { Task { await opened() } }
        }
    }

    /// 進行中的排前面，剩下的位置給最近結束的
    private var recent: [DownloadJob] {
        let busy = store.jobs.filter { !$0.isSettled }
        let settled = store.jobs.filter(\.isSettled)
        return Array((busy + settled).prefix(Self.rowLimit))
    }

    private func opened() async {
        store.refreshFiles()
        await clipboard.refresh(store)
    }

    private func bringForward(_ open: () -> Void) {
        NSApp.activate()
        open()
    }
}

/// 小視窗上半部：剪貼簿的連結或輸入欄，加上格式和下載按鈕
private struct NewDownload: View {
    @Environment(DownloadStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(\.openSettings) private var openSettings
    let clipboard: ClipboardLink
    @State private var text = ""
    @State private var problem: String?

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: 12) {
            if let offer = clipboard.offer {
                found(offer)
            } else {
                LinkField(text: $text, submit: download)
                    .onChange(of: text) { problem = nil }
                if let problem { ProblemLabel(text: problem).font(.callout) }
            }
            HStack(spacing: 8) {
                Picker("格式", selection: $settings.format) {
                    ForEach(MediaFormat.allCases) { Text($0.rawValue.uppercased()).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fillingWidth()
                QualityPicker().labelsHidden().fixedSize()
            }
            Button(action: download) { Text("下載").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(!canDownload)
        }
        .buttonBorderShape(.capsule)
    }

    private func found(_ offer: ClipboardLink.Offer) -> some View {
        HStack(spacing: 12) {
            RemoteThumbnail(key: offer.links[0].key, url: offer.info?.thumbnail, symbol: "film")
                .id(offer.info?.thumbnail)
                .frame(width: 72, height: 41)
                .clipShape(.rect(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 3) {
                Group {
                    if let error = offer.error {
                        ProblemLabel(text: error.message)
                    } else if offer.isReading {
                        Text("正在讀取影片資料")
                    } else {
                        Text(offer.links.count > 1 ? "剪貼簿裡的 \(offer.links.count) 個連結" : "剪貼簿裡的連結")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                Text(offer.info?.title ?? offer.links[0].url.shortText)
                    .fontWeight(.semibold)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button("改貼其他連結", systemImage: "xmark.circle.fill") { clipboard.dismiss() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("改貼其他連結")
        }
    }

    private var canDownload: Bool {
        guard case .missing = store.tools else {
            return clipboard.offer != nil || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return false
    }

    private func download() {
        if clipboard.offer != nil {
            clipboard.download(with: store)
        } else if let reason = store.add(text) {
            problem = reason.message
        } else {
            text = ""
        }
    }
}

private struct PanelRow: View {
    @Environment(DownloadStore.self) private var store
    let job: DownloadJob

    var body: some View {
        HStack(spacing: 12) {
            Thumbnail(job: job)
                .frame(width: 56, height: 32)
                .clipShape(.rect(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 3) {
                Text(job.title).fontWeight(.semibold).lineLimit(1).help(job.title)
                if job.isActive {
                    Group {
                        // 分成兩個元件，不然從不確定的進度切換過來時會停在動畫狀態
                        if let fraction = job.fraction { ProgressView(value: fraction) } else { ProgressView() }
                    }
                    .progressViewStyle(.linear)
                    .controlSize(.mini)
                }
                Group {
                    if let error = job.error { ProblemLabel(text: error.message) } else { Text(job.status) }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .help(job.detail)
            }
            Spacer(minLength: 0)
            action
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .imageScale(.large)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .contentShape(.rect)
        .onTapGesture(count: 2) { store.open(job) }
        .contextMenu { JobMenu(jobs: [job]) }
    }

    @ViewBuilder private var action: some View {
        if !job.isSettled {
            Button("停止", systemImage: "xmark.circle.fill") { store.cancel(job) }.help("停止")
        } else if !job.existingFiles.isEmpty {
            Button("在 Finder 中顯示", systemImage: "magnifyingglass.circle.fill") { store.reveal([job]) }.help("在 Finder 中顯示")
        } else {
            Button("重新下載", systemImage: "arrow.clockwise.circle.fill") { store.retry(job) }.help("重新下載")
        }
    }
}

extension URL {
    /// 去掉 https:// 和 www.，在窄的地方顯示
    var shortText: String {
        absoluteString.replacing(/^https?:\/\/(www\.)?/, with: "")
    }
}
