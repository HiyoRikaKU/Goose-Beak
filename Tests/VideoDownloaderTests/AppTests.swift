import AppKit
import DownloaderCore
import Foundation
import Testing
@testable import VideoDownloader

@MainActor
@Suite("app 邏輯")
struct AppTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "vd-app-\(UUID().uuidString)")
    let settings: AppSettings

    init() throws {
        let suite = "vd-tests-\(UUID().uuidString)"
        settings = AppSettings(defaults: try #require(UserDefaults(suiteName: suite)))
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func link(_ id: String) throws -> VideoLink {
        try VideoLink.parse("https://youtu.be/\(id)").get()[0]
    }

    private func job(_ id: String, _ state: DownloadJob.State, info: MediaInfo? = nil) throws -> DownloadJob {
        DownloadJob(link: try link(id), options: settings.options, info: info, state: state)
    }

    @Test func columnsFollowWindowWidth() {
        #expect(ThumbnailWall.columnCount(for: 100) == 1)
        #expect(ThumbnailWall.columnCount(for: 620) == 2)
        #expect(ThumbnailWall.columnCount(for: 720) == 3)
        #expect(ThumbnailWall.columnCount(for: 920) == 3)
        #expect(ThumbnailWall.columnCount(for: 1440) == 6)
    }

    @Test func filters() throws {
        let file = folder.appending(path: "a.mp4")
        let jobs = [
            try job("waiting0000", .waiting),
            try job("converting0", .converting(0.5)),
            try job("finished000", .finished(files: [file], failedItems: 0)),
            try job("failed00000", .failed(.init(.network))),
        ]
        #expect(jobs.map(JobFilter.active.includes) == [true, true, false, false])
        #expect(jobs.map(JobFilter.finished.includes) == [false, false, true, false])
        #expect(jobs.allSatisfy(JobFilter.all.includes))
    }

    @Test func statusNoticesMovedFiles() throws {
        let file = folder.appending(path: "影片.mp4")
        try Data(count: 2_000_000).write(to: file)
        let job = try job("finished000", .finished(files: [file], failedItems: 0))
        #expect(job.status == "2 MB　MP4 1080p")
        try FileManager.default.removeItem(at: file)
        job.refreshFiles()
        #expect(job.status == "檔案已移走或刪除")
    }

    @Test func progressOfPostWithSeveralVideos() throws {
        let job = try job("several0000", .downloading(.init(fraction: 0.5, secondsLeft: 13)), info: MediaInfo(itemIndex: 2, itemCount: 4))
        #expect(job.fraction == 0.375)
        #expect(job.status == "第 2 / 4 部　50%　剩下 13 秒")
    }

    @Test func thumbnailStaysOnFirstVideo() throws {
        let job = try job("several0000", .preparing)
        job.apply(.info(MediaInfo(title: "一", thumbnail: URL(string: "https://a.example/1.jpg"))))
        job.apply(.info(MediaInfo(title: "二", thumbnail: URL(string: "https://a.example/2.jpg"))))
        #expect(job.title == "二")
        #expect(job.info?.thumbnail?.lastPathComponent == "1.jpg")
    }

    @Test func historySurvivesRestart() throws {
        let history = HistoryFile(url: folder.appending(path: "history.json"))
        let file = folder.appending(path: "a.mp4")
        try Data(count: 10).write(to: file)
        history.save([
            try job("finished000", .finished(files: [file], failedItems: 1), info: MediaInfo(title: "標題", uploader: "作者")),
            try job("failed00000", .failed(.init(.needsLogin, detail: "ERROR"))),
            try job("running0000", .downloading(.init(fraction: 0.5))),
        ])
        let loaded = history.load()
        #expect(loaded.map(\.title) == ["標題", "youtu.be/failed00000", "youtu.be/running0000"])
        #expect(loaded[0].state == .finished(files: [file], failedItems: 1))
        #expect(loaded[1].error?.kind == .needsLogin)
        // 結束 app 時還在下載的，下次顯示為已停止
        #expect(loaded[2].state == .cancelled)
    }

    @Test func menuBarIconAdaptsToMenuBarColor() throws {
        for fraction in [nil, 0, 0.6, 1] as [Double?] {
            let image = MenuBarIcon.image(fraction: fraction)
            #expect(image.isTemplate && image.size.height <= 22)
            // ICON_OUT=資料夾 時把圖示放大存檔，方便檢查
            guard let out = ProcessInfo.processInfo.environment["ICON_OUT"] else { continue }
            for scale in [2, 16] {
                let bitmap = try #require(NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: Int(image.size.width) * scale, pixelsHigh: Int(image.size.height) * scale,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
                ))
                bitmap.size = image.size
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
                image.draw(in: NSRect(origin: .zero, size: image.size))
                NSGraphicsContext.restoreGraphicsState()
                let name = "menubar-\(fraction.map { String(Int($0 * 100)) } ?? "idle")@\(scale)x.png"
                try bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: out).appending(path: name))
            }
        }
    }

    // MARK: - 剪貼簿

    @Test func clipboardIsReadOncePerCopy() async throws {
        let store = DownloadStore(settings: settings, history: nil, workRoot: folder)
        var change = 1, reads = 0, text: String? = "看這個 https://youtu.be/jNQXAC9IVRw"
        let clipboard = ClipboardLink(changeCount: { change }, readText: { reads += 1; return text })

        await clipboard.refresh(store)
        #expect(clipboard.offer?.links.map(\.key) == ["youtube:jNQXAC9IVRw"])
        clipboard.dismiss()
        await clipboard.refresh(store)
        #expect(clipboard.offer == nil && reads == 1)

        (change, text) = (2, "一般文字")
        await clipboard.refresh(store)
        #expect(clipboard.offer == nil && reads == 2)
    }

    @Test(arguments: [
        ("https://youtu.be/jNQXAC9IVRw", true),
        ("看這個 https://www.instagram.com/reel/Chunk8-jurw/ 很好笑", true),
        ("明天下午三點開會", false),
    ])
    func detectsLinksBeforeReading(text: String, hasLink: Bool) async {
        // 用自己的剪貼簿，不動到系統那一份
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString(text, forType: .string)
        #expect(await ClipboardLink.linkText(from: board.name) == (hasLink ? text : nil))
    }

    @Test func knownTitleIsReused() throws {
        let store = DownloadStore(settings: settings, history: nil, workRoot: folder)
        store.add([try link("jNQXAC9IVRw")], info: MediaInfo(title: "Me at the zoo"))
        settings.format = .mp3
        store.add([try link("jNQXAC9IVRw")])
        #expect(store.jobs.map(\.title) == ["Me at the zoo", "Me at the zoo"])
        store.stopAll()
    }

    @Test func clipboardIsLeftAloneWhenTurnedOff() async {
        settings.offersClipboardLink = false
        let store = DownloadStore(settings: settings, history: nil, workRoot: folder)
        var reads = 0
        let clipboard = ClipboardLink(changeCount: { 1 }, readText: { reads += 1; return "https://youtu.be/jNQXAC9IVRw" })
        await clipboard.refresh(store)
        #expect(reads == 0 && clipboard.offer == nil)
    }
}
