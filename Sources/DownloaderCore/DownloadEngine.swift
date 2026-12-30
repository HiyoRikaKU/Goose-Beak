import Foundation

/// 一次下載的完整流程：yt-dlp 抓檔 → ffmpeg 合併或轉檔 → 移到使用者的資料夾
public struct DownloadEngine: Sendable {
    public let tools: Toolset
    let workRoot: URL

    public init(tools: Toolset, workRoot: URL = DownloadEngine.defaultWorkRoot) {
        self.tools = tools
        self.workRoot = workRoot
    }

    public static var defaultWorkRoot: URL {
        URL.cachesDirectory.appending(path: "VideoDownloader/Work", directoryHint: .isDirectory)
    }

    /// 上次沒收乾淨的暫存檔，開啟 app 時清掉
    public static func removeLeftovers(in root: URL = defaultWorkRoot) {
        try? FileManager.default.removeItem(at: root)
    }

    /// 停止接收事件（取消 Task）就會停掉下載並清掉暫存檔
    public func download(_ link: VideoLink, options: DownloadOptions) -> AsyncThrowingStream<DownloadEvent, Error> {
        AsyncThrowingStream { stream in
            let task = Task {
                let work = workRoot.appending(path: UUID().uuidString, directoryHint: .isDirectory)
                var failure: Error?
                do {
                    try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
                    try await run(link, options, in: work) { stream.yield($0) }
                } catch {
                    failure = Self.normalized(error)
                }
                // 先清掉暫存檔再回報結束，之後立刻關掉 app 也不會留下檔案
                try? FileManager.default.removeItem(at: work)
                stream.finish(throwing: failure)
            }
            stream.onTermination = { _ in task.cancel() }
        }
    }

    /// 只讀標題、縮圖等資料，不下載。貼文裡有多部影片時回傳第一部
    public func info(for link: VideoLink, cookies: CookieSource) async throws -> MediaInfo {
        let output = Collected(), messages = Collected()
        _ = try await ChildProcess().run(
            tools.ytdlp,
            Self.commonArguments(cookies: cookies)
                + ["--skip-download", "--playlist-items", "1", "--print", "@M \(YTDLPLine.infoTemplate)", "--", link.url.absoluteString],
            environment: tools.environment
        ) { source, line in
            (source == .out ? output : messages).append(line)
        }
        for line in output.all {
            if case .info(let info) = YTDLPLine(line) { return info }
        }
        throw DownloadError.classify(messages.all)
    }

    static func normalized(_ error: Error) -> Error {
        if error is DownloadError || error is CancellationError { return error }
        let cocoa = error as NSError
        if cocoa.domain == NSCocoaErrorDomain {
            if cocoa.code == NSFileWriteOutOfSpaceError { return DownloadError(.diskFull, detail: cocoa.localizedDescription) }
            if [NSFileWriteNoPermissionError, NSFileWriteVolumeReadOnlyError, NSFileNoSuchFileError].contains(cocoa.code) {
                return DownloadError(.folderUnwritable, detail: cocoa.localizedDescription)
            }
        }
        return DownloadError(.unknown, detail: cocoa.localizedDescription)
    }

    // MARK: - 流程

    private func run(_ link: VideoLink, _ options: DownloadOptions, in work: URL, emit: @escaping @Sendable (DownloadEvent) -> Void) async throws {
        let (code, paths, messages) = try await fetch(link, options, in: work, emit: emit)
        let failed = code == 0 ? 0 : messages.filter { $0.hasPrefix("ERROR:") }.count

        let ffmpeg = FFmpeg(tools: tools)
        var saved: [URL] = []
        for path in paths {
            var file = URL(filePath: path)
            let name = file.deletingPathExtension().lastPathComponent
            if options.format == .mp4, options.codec == .h264 {
                let probe = try await ffmpeg.probe(file)
                if !probe.isH264Playable {
                    file = try await ffmpeg.convertToH264(file, probe: probe) { emit(.converting($0)) }
                }
            }
            try Task.checkCancellation()
            saved.append(try Self.move(file, named: name, to: options.destination))
        }
        emit(.finished(files: saved, failedItems: failed))
    }

    /// YouTube 偶爾會給出立刻失效的網址（403），重新讀一次影片資料通常就能下載，已經下載的部分會接續
    private func fetch(
        _ link: VideoLink, _ options: DownloadOptions, in work: URL, emit: @escaping @Sendable (DownloadEvent) -> Void
    ) async throws -> (code: Int32, paths: [String], messages: [String]) {
        var attempt = 1
        while true {
            let reader = OutputReader(emit: emit)
            let code = try await ChildProcess().run(
                tools.ytdlp,
                Self.arguments(for: link, options: options, work: work, ffmpeg: tools.ffmpeg),
                environment: tools.environment
            ) { _, line in
                reader.handle(line)
            }
            let (paths, messages) = reader.result
            // 多部影片的貼文只要有一部成功就算完成，另外回報失敗的數量
            if !paths.isEmpty { return (code, paths, messages) }
            let error = DownloadError.classify(messages)
            guard error.kind == .forbidden, attempt < 3 else { throw error }
            try await Task.sleep(for: .seconds(2 * attempt))
            attempt += 1
        }
    }

    static func commonArguments(cookies: CookieSource) -> [String] {
        ["--ignore-config", "--no-playlist", "--no-warnings", "--color", "never", "--socket-timeout", "20", "--retries", "5"]
            + (cookies == .none ? [] : ["--cookies-from-browser", cookies.rawValue])
    }

    static func arguments(for link: VideoLink, options: DownloadOptions, work: URL, ffmpeg: URL) -> [String] {
        var arguments = commonArguments(cookies: options.cookies) + [
            "--ffmpeg-location", ffmpeg.deletingLastPathComponent().path(percentEncoded: false),
            "--concurrent-fragments", "4",
            "--match-filters", "!is_live",
            "--embed-metadata",
            // 每部影片放自己的子資料夾，同名的貼文才不會互相覆蓋
            "--paths", work.path(percentEncoded: false),
            "--output", "%(autonumber)s/%(title).150B.%(ext)s",
        ] + YTDLPLine.arguments

        switch options.format {
        case .mp4:
            let size = options.quality == .best ? "res" : "res:\(options.quality.rawValue)"
            // 解析度優先，其次 SDR 和 H.264，能不轉檔就不轉
            let sort = options.codec == .h264 ? "\(size),+hdr,vcodec:h264,acodec:aac" : size
            arguments += ["--format-sort", sort, "--merge-output-format", options.codec == .h264 ? "mp4/mkv" : "mp4"]
        case .mp3:
            arguments += ["--format", "ba/b", "--extract-audio", "--audio-format", "mp3", "--audio-quality", "0"]
        case .m4a:
            arguments += ["--format", "ba[ext=m4a]/ba/b", "--extract-audio", "--audio-format", "m4a"]
        }
        return arguments + ["--", link.url.absoluteString]
    }

    /// 檔名重複時比照 Finder 在後面加數字，不覆蓋原有檔案
    static func move(_ file: URL, named name: String, to folder: URL) throws -> URL {
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let ending = file.pathExtension
        for number in 1...9999 {
            let target = folder.appending(path: number == 1 ? "\(name).\(ending)" : "\(name) \(number).\(ending)")
            do {
                try manager.moveItem(at: file, to: target)
                return target
            } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileWriteFileExistsError {
                continue
            }
        }
        throw DownloadError(.folderUnwritable, detail: name)
    }
}

/// 把 yt-dlp 的輸出轉成事件，stdout 和 stderr 會從不同執行緒進來，所以要上鎖
private final class OutputReader: @unchecked Sendable {
    private let emit: @Sendable (DownloadEvent) -> Void
    private let lock = NSLock()
    private var tracker = ProgressTracker()
    private var paths: [String] = []
    private var messages: [String] = []

    init(emit: @escaping @Sendable (DownloadEvent) -> Void) {
        self.emit = emit
    }

    var result: (paths: [String], messages: [String]) { lock.withLock { (paths, messages) } }

    func handle(_ line: String) {
        lock.withLock {
            switch YTDLPLine(line) {
            case .info(let info):
                tracker.startItem()
                emit(.info(info))
            case .parts(let parts):
                tracker.setParts(parts)
            case .progress(let id, let downloaded, let total, let speed, let eta):
                emit(.progress(tracker.update(id: id, downloaded: downloaded, total: total, speed: speed, eta: eta)))
            case .partFinished(let id, let bytes):
                tracker.finish(id, bytes: bytes)
            case .postprocess(let name, let started):
                if started, ["Merger", "ExtractAudio"].contains(name) { emit(.processing) }
            case .output(let path):
                paths.append(path)
            case .other(let text):
                messages.append(text)
            }
        }
    }
}
