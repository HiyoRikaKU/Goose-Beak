import AppKit
import DownloaderCore
import Observation

@MainActor @Observable
final class DownloadStore {
    enum Tools: Equatable {
        case checking
        case ready(Toolset)
        case missing([Toolset.Tool])
    }

    private(set) var jobs: [DownloadJob] = []
    private(set) var tools: Tools = .checking
    let settings: AppSettings

    @ObservationIgnored private var tasks: [DownloadJob.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private let history: HistoryFile?
    @ObservationIgnored private let workRoot: URL

    init(settings: AppSettings, history: HistoryFile? = HistoryFile(), workRoot: URL = DownloadEngine.defaultWorkRoot) {
        self.settings = settings
        self.history = history
        self.workRoot = workRoot
        jobs = history?.load() ?? []
        DownloadEngine.removeLeftovers(in: workRoot)
        Task { await locateTools() }
    }

    var activeCount: Int { jobs.count { $0.isActive } }
    var waitingCount: Int { jobs.count { $0.isWaiting } }
    var hasSettledJobs: Bool { jobs.contains { $0.isSettled } }

    /// 所有進行中項目的平均進度，沒有下載時為 nil
    var overallFraction: Double? {
        let active = jobs.filter(\.isActive)
        guard !active.isEmpty else { return nil }
        return active.reduce(0) { $0 + ($1.fraction ?? 0) } / Double(active.count)
    }

    var engine: DownloadEngine? {
        guard case .ready(let toolset) = tools else { return nil }
        return DownloadEngine(tools: toolset, workRoot: workRoot)
    }

    func locateTools() async {
        tools = .checking
        switch await Toolset.locate() {
        case .success(let found): tools = .ready(found)
        case .failure(let missing): tools = .missing(missing.tools)
        }
        startWaiting()
    }

    // MARK: - 加入

    /// 回傳 nil 代表成功，否則是不能加入的原因
    @discardableResult
    func add(_ text: String) -> VideoLink.Rejection? {
        switch VideoLink.parse(text) {
        case .failure(let reason):
            return reason
        case .success(let links):
            add(links)
            return nil
        }
    }

    /// info 是已經讀到的影片資料，有的話一加入就有標題和縮圖
    func add(_ links: [VideoLink], info: MediaInfo? = nil) {
        let options = settings.options
        for link in links {
            // 同一部影片正在下載同樣的格式時不重複加入
            if jobs.contains(where: { !$0.isSettled && $0.link.key == link.key && $0.options == options }) { continue }
            // 以前下載過同一部的話，先沿用當時的標題和縮圖
            let known = (link == links.first ? info : nil) ?? jobs.first { $0.link.key == link.key }?.info
            jobs.insert(DownloadJob(link: link, options: options, info: known), at: 0)
        }
        startWaiting()
    }

    // MARK: - 執行

    private func startWaiting() {
        guard let engine else { return }
        // 新的排在上面，但先加入的先下載
        for job in jobs.reversed() where job.isWaiting {
            guard tasks.count < settings.parallelDownloads else { return }
            start(job, with: engine)
        }
    }

    private func start(_ job: DownloadJob, with engine: DownloadEngine) {
        job.state = .preparing
        tasks[job.id] = Task {
            do {
                for try await event in engine.download(job.link, options: job.options) {
                    job.apply(event)
                }
                if Task.isCancelled { job.state = .cancelled }
            } catch is CancellationError {
                job.state = .cancelled
            } catch let error as DownloadError {
                job.state = .failed(error)
            } catch {
                job.state = .failed(DownloadError(.unknown, detail: error.localizedDescription))
            }
            tasks[job.id] = nil
            save()
            startWaiting()
        }
    }

    func cancel(_ job: DownloadJob) {
        if let task = tasks[job.id] {
            task.cancel()
        } else if job.isWaiting {
            job.state = .cancelled
        }
    }

    func retry(_ job: DownloadJob) {
        guard job.isSettled else { return }
        // 登入來源可能剛改過，用目前的設定；格式和畫質維持原本的選擇
        job.options.cookies = settings.cookies
        job.state = .waiting
        startWaiting()
    }

    func settingsChanged() { startWaiting() }

    // MARK: - 移除

    /// 只從清單移除，不會刪除已下載的檔案
    func remove(_ ids: Set<DownloadJob.ID>) {
        for job in jobs where ids.contains(job.id) { cancel(job) }
        jobs.removeAll { ids.contains($0.id) }
        ThumbnailCache.shared.keepOnly(Set(jobs.map(\.link.key)))
        save()
    }

    func removeSettled() {
        remove(Set(jobs.filter(\.isSettled).map(\.id)))
    }

    func stopAll() {
        for task in tasks.values { task.cancel() }
    }

    var isIdle: Bool { tasks.isEmpty }

    private func save() { history?.save(jobs) }

    // MARK: - 檔案

    func refreshFiles() {
        for job in jobs { job.refreshFiles() }
    }

    func open(_ job: DownloadJob) {
        job.refreshFiles()
        guard let file = job.existingFiles.first else { return }
        NSWorkspace.shared.open(file)
    }

    func reveal(_ jobs: [DownloadJob]) {
        for job in jobs { job.refreshFiles() }
        let files = jobs.flatMap(\.existingFiles)
        guard !files.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(files)
    }

    func openFolder() {
        try? FileManager.default.createDirectory(at: settings.folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(settings.folder)
    }
}
