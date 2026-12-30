import DownloaderCore
import Foundation
import Observation

@MainActor @Observable
final class DownloadJob: Identifiable {
    enum State: Equatable {
        case waiting
        /// 讀取影片資料，還沒開始傳輸
        case preparing
        case downloading(ProgressSnapshot)
        case processing
        case converting(Double?)
        case finished(files: [URL], failedItems: Int)
        case failed(DownloadError)
        case cancelled
    }

    let id: UUID
    let link: VideoLink
    var options: DownloadOptions
    var info: MediaInfo?
    var state: State = .waiting
    var addedAt: Date
    /// 還在原位的檔案和總大小，由 refreshFiles 更新，畫面重畫時不用一直讀磁碟
    private(set) var existingFiles: [URL] = []
    private(set) var totalSize: Int64 = 0

    init(id: UUID = UUID(), link: VideoLink, options: DownloadOptions, info: MediaInfo? = nil, state: State = .waiting, addedAt: Date = .now) {
        self.id = id
        self.link = link
        self.options = options
        self.info = info
        self.state = state
        self.addedAt = addedAt
        refreshFiles()
    }

    var title: String { info?.title ?? link.url.shortText }

    var isActive: Bool {
        switch state {
        case .preparing, .downloading, .processing, .converting: true
        default: false
        }
    }

    var isWaiting: Bool { state == .waiting }
    var isSettled: Bool { !isActive && !isWaiting }

    var files: [URL] {
        if case .finished(let files, _) = state { files } else { [] }
    }

    /// 檔案可能被使用者移走或刪掉
    func refreshFiles() {
        let found = files.filter { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
        let size = found.reduce(Int64(0)) { sum, file in
            let bytes = try? FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))[.size] as? Int64
            return sum + (bytes ?? 0)
        }
        if found != existingFiles { existingFiles = found }
        if size != totalSize { totalSize = size }
    }

    var error: DownloadError? {
        if case .failed(let error) = state { error } else { nil }
    }

    /// 進度條的值，nil 代表不確定的進度
    var fraction: Double? {
        let item: Double? = switch state {
        case .downloading(let progress): progress.fraction
        case .converting(let value): value
        default: nil
        }
        // 一則貼文有多部影片時，進度條代表整則貼文
        guard case .downloading = state, let item, let index = info?.itemIndex, let count = info?.itemCount, count > 1 else { return item }
        return (Double(index - 1) + item) / Double(count)
    }

    func apply(_ event: DownloadEvent) {
        switch event {
        case .info(var info):
            // 一則貼文有多部影片時，縮圖固定用第一部
            info.thumbnail = self.info?.thumbnail ?? info.thumbnail
            self.info = info
        case .progress(let progress):
            state = .downloading(progress)
        case .processing:
            state = .processing
        case .converting(let value):
            state = .converting(value)
        case .finished(let files, let failed):
            state = .finished(files: files, failedItems: failed)
            refreshFiles()
        }
    }
}
