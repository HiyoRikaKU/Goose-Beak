import DownloaderCore
import Foundation

/// 下載紀錄，下次開啟 app 時還在
struct HistoryFile {
    private struct Entry: Codable {
        var id: UUID
        var link: VideoLink
        var options: DownloadOptions
        var info: MediaInfo?
        var addedAt: Date
        var files: [URL]?
        var failedItems: Int?
        var error: DownloadError?
    }

    private static let limit = 200
    let url: URL

    init(url: URL = AppPaths.support.appending(path: "history.json")) {
        self.url = url
    }

    @MainActor func load() -> [DownloadJob] {
        guard let data = try? Data(contentsOf: url), let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return entries.map { entry in
            let state: DownloadJob.State = if let files = entry.files {
                .finished(files: files, failedItems: entry.failedItems ?? 0)
            } else if let error = entry.error {
                .failed(error)
            } else {
                .cancelled
            }
            return DownloadJob(id: entry.id, link: entry.link, options: entry.options, info: entry.info, state: state, addedAt: entry.addedAt)
        }
    }

    @MainActor func save(_ jobs: [DownloadJob]) {
        let entries = jobs.prefix(Self.limit).map { job in
            var entry = Entry(id: job.id, link: job.link, options: job.options, info: job.info, addedAt: job.addedAt)
            if case .finished(let files, let failed) = job.state { (entry.files, entry.failedItems) = (files, failed) }
            entry.error = job.error
            return entry
        }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(Array(entries)).write(to: url, options: .atomic)
    }
}
