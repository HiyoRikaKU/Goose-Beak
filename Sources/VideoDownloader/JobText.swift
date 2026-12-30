import DownloaderCore
import Foundation

// 縮圖牆和選單列小視窗共用的狀態文字

extension DownloadJob {
    var formatLabel: String {
        options.format == .mp4 ? "MP4 \(options.quality.label)" : options.format.rawValue.uppercased()
    }

    var status: String {
        switch state {
        case .waiting: "等待中　\(formatLabel)"
        case .preparing: "正在讀取影片資料"
        case .downloading(let progress): downloadingText(progress)
        case .processing: options.format.isAudio ? "正在轉成 \(options.format.rawValue.uppercased())" : "正在合併影像與聲音"
        case .converting(let value): ["轉檔中", value.map(Self.percent)].compactMap(\.self).joined(separator: "　")
        case .finished(let files, let failed): finishedText(files, failed)
        case .cancelled: "已停止"
        case .failed(let error): error.message
        }
    }

    /// 滑鼠停留時顯示的細節
    var detail: String {
        switch state {
        case .downloading(let progress):
            var words = [Format.bytes(progress.downloadedBytes) + (progress.totalBytes.map { " / \(Format.bytes($0))" } ?? "")]
            if let speed = progress.bytesPerSecond { words.append("\(Format.bytes(Int64(speed)))/秒") }
            return words.joined(separator: "　")
        case .failed(let error): return error.detail
        default: return title
        }
    }

    private static func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)))
    }

    private func downloadingText(_ progress: ProgressSnapshot) -> String {
        var words: [String] = []
        if let index = info?.itemIndex, let count = info?.itemCount, count > 1 { words.append("第 \(index) / \(count) 部") }
        words.append(progress.fraction.map(Self.percent) ?? Format.bytes(progress.downloadedBytes))
        if let left = progress.secondsLeft { words.append("剩下 \(Format.remaining(left))") }
        return words.joined(separator: "　")
    }

    private func finishedText(_ files: [URL], _ failed: Int) -> String {
        guard !existingFiles.isEmpty else { return "檔案已移走或刪除" }
        var words = [Format.bytes(totalSize), files.count > 1 ? "\(files.count) 部影片" : formatLabel]
        if failed > 0 { words.append("\(failed) 部失敗") }
        return words.joined(separator: "　")
    }
}
