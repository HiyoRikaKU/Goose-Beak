import AppKit
import DownloaderCore
import SwiftUI

enum JobFilter: String, CaseIterable, Identifiable {
    case all, active, finished

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: "全部"
        case .active: "下載中"
        case .finished: "已完成"
        }
    }

    var emptyText: String {
        switch self {
        case .all: "沒有下載項目"
        case .active: "沒有正在下載的項目"
        case .finished: "沒有已完成的項目"
        }
    }

    @MainActor func includes(_ job: DownloadJob) -> Bool {
        switch self {
        case .all: true
        case .active: !job.isSettled
        case .finished: !job.files.isEmpty
        }
    }
}

struct MainView: View {
    @Environment(DownloadStore.self) private var store
    @State private var filter = JobFilter.all

    var body: some View {
        content
            .frame(minWidth: 620, maxWidth: .infinity, minHeight: 420, maxHeight: .infinity)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("顯示", selection: $filter) {
                        ForEach(JobFilter.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("打開儲存位置", systemImage: "folder") { store.openFolder() }
                        .help("打開儲存位置")
                    SettingsLink { Label("設定", systemImage: "gearshape") }
                        .help("設定")
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                store.add(urls.map(\.absoluteString).joined(separator: "\n")) == nil
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                store.refreshFiles()
            }
    }

    @ViewBuilder private var content: some View {
        if case .missing(let tools) = store.tools {
            MissingToolsView(tools: tools)
        } else {
            let jobs = store.jobs.filter(filter.includes)
            Group {
                if jobs.isEmpty {
                    ContentUnavailableView(filter.emptyText, systemImage: "arrow.down.circle")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ThumbnailWall(jobs: jobs)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { LinkDock() }
        }
    }
}

/// 浮在底部的輸入列
private struct LinkDock: View {
    @Environment(DownloadStore.self) private var store
    @State private var text = ""
    @State private var problem: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let problem {
                ProblemLabel(text: problem)
                    .font(.callout)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .floatingGlass()
                    .padding(.leading, 20)
            }
            HStack(spacing: 8) {
                LinkField(text: $text, submit: submit)
                    .focused($focused)
                FormatPicker().labelsHidden().fixedSize()
                QualityPicker().labelsHidden().fixedSize()
                Button("下載", action: submit)
                    .buttonStyle(.borderedProminent)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .controlSize(.large)
            .buttonBorderShape(.capsule)
            .padding(10)
            .floatingGlass()
        }
        .frame(maxWidth: 680)
        .padding(.horizontal, 28)
        .padding(.top, 8)
        .padding(.bottom, 20)
        .onAppear { focused = true }
        .onChange(of: text) { problem = nil }
    }

    private func submit() {
        if let reason = store.add(text) {
            problem = reason.message
        } else {
            text = ""
            problem = nil
        }
        focused = true
    }
}

private struct MissingToolsView: View {
    @Environment(DownloadStore.self) private var store
    let tools: [Toolset.Tool]

    private var command: String {
        var packages: [String] = []
        if tools.contains(.ytdlp) { packages.append("yt-dlp") }
        if tools.contains(.ffmpeg) || tools.contains(.ffprobe) { packages.append("ffmpeg") }
        return "brew install " + packages.joined(separator: " ")
    }

    var body: some View {
        ContentUnavailableView {
            Label("找不到 \(tools.map(\.rawValue).joined(separator: "、"))", systemImage: "shippingbox")
        } description: {
            Text("在終端機執行 \(Text(command).monospaced())")
                .textSelection(.enabled)
        } actions: {
            Button("拷貝指令") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
            }
            Button("重新檢查") { Task { await store.locateTools() } }
        }
    }
}
