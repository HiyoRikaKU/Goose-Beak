import Foundation
import Testing
@testable import DownloaderCore

/// 真的連到 YouTube 和 Instagram 下載，用 LIVE=1 swift test 執行
@Suite("實際下載", .enabled(if: ProcessInfo.processInfo.environment["LIVE"] == "1"))
struct LiveTests {
    struct Outcome {
        var files: [URL] = []
        var info: [MediaInfo] = []
        var fractions: [Double] = []
        var converted = false
        var failedItems = 0
    }

    static func fetch(_ text: String, _ change: (inout DownloadOptions) -> Void = { _ in }, body: (Outcome, DownloadEngine) async throws -> Void) async throws {
        let base = FileManager.default.temporaryDirectory.appending(path: "vd-live-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let engine = DownloadEngine(tools: try await Toolset.locate().get(), workRoot: base.appending(path: "work"))
        var options = DownloadOptions(destination: base.appending(path: "out"))
        change(&options)
        var outcome = Outcome()
        for try await event in engine.download(try VideoLink.parse(text).get()[0], options: options) {
            switch event {
            case .info(let info): outcome.info.append(info)
            case .progress(let progress): if let value = progress.fraction { outcome.fractions.append(value) }
            case .converting: outcome.converted = true
            case .processing: break
            case .finished(let files, let failed): (outcome.files, outcome.failedItems) = (files, failed)
            }
        }
        // 完成後暫存資料夾要是空的
        #expect(((try? FileManager.default.contentsOfDirectory(atPath: engine.workRoot.path)) ?? []).isEmpty)
        try await body(outcome, engine)
    }

    static func probe(_ url: URL, _ engine: DownloadEngine) async throws -> MediaProbe {
        try await FFmpeg(tools: engine.tools).probe(url)
    }

    @Test(.timeLimit(.minutes(2))) func youtubeVideo() async throws {
        try await Self.fetch("https://www.youtube.com/watch?v=jNQXAC9IVRw") { outcome, engine in
            #expect(outcome.files.map(\.lastPathComponent) == ["Me at the zoo.mp4"])
            #expect(outcome.info.first?.uploader == "jawed")
            #expect(outcome.fractions == outcome.fractions.sorted())
            let probe = try await Self.probe(outcome.files[0], engine)
            #expect(probe.isH264Playable && probe.audio != nil)
            #expect(abs((probe.seconds ?? 0) - 19) < 1)
        }
    }

    @Test(.timeLimit(.minutes(2))) func youtubeMP3() async throws {
        try await Self.fetch("https://youtu.be/jNQXAC9IVRw", { $0.format = .mp3 }) { outcome, engine in
            #expect(outcome.files.map(\.pathExtension) == ["mp3"])
            let probe = try await Self.probe(outcome.files[0], engine)
            #expect(probe.audio?.codec_name == "mp3")
        }
    }

    @Test(.timeLimit(.minutes(2))) func youtubeM4A() async throws {
        try await Self.fetch("https://youtu.be/jNQXAC9IVRw", { $0.format = .m4a }) { outcome, engine in
            let probe = try await Self.probe(outcome.files[0], engine)
            #expect(probe.audio?.codec_name == "aac")
        }
    }

    @Test(.timeLimit(.minutes(2))) func instagramReel() async throws {
        try await Self.fetch("https://www.instagram.com/reel/Chunk8-jurw/") { outcome, engine in
            #expect(outcome.files.count == 1)
            let probe = try await Self.probe(outcome.files[0], engine)
            #expect(probe.isH264Playable)
        }
    }

    @Test(.timeLimit(.minutes(2))) func instagramVideoKeepsItsAudio() async throws {
        try await Self.fetch("https://www.instagram.com/p/BA-pQFBG8HZ/") { outcome, engine in
            let probe = try await Self.probe(outcome.files[0], engine)
            #expect(probe.video?.codec_name == "h264" && probe.audio?.codec_name == "aac")
        }
    }

    @Test(.timeLimit(.minutes(2))) func instagramPostWithSeveralVideos() async throws {
        try await Self.fetch("https://www.instagram.com/p/BQ0eAlwhDrw/") { outcome, _ in
            // 三部影片標題相同，每一部都要留下來
            #expect(outcome.files.count == 3)
            #expect(Set(outcome.files).count == 3)
            #expect(outcome.info.map(\.itemIndex) == [1, 2, 3])
        }
    }

    @Test(.timeLimit(.minutes(2))) func youtubeShort() async throws {
        try await Self.fetch("https://www.youtube.com/shorts/hbVNV68LKy4", { $0.quality = .p480 }) { outcome, engine in
            let probe = try await Self.probe(outcome.files[0], engine)
            #expect(probe.isH264Playable && probe.audio != nil)
            // Shorts 是直式影片
            #expect((probe.video?.height ?? 0) > (probe.video?.width ?? 0))
        }
    }

    @Test(.timeLimit(.minutes(2))) func playlistGoesThroughItsVideos() async throws {
        let base = FileManager.default.temporaryDirectory.appending(path: "vd-list-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let engine = DownloadEngine(tools: try await Toolset.locate().get(), workRoot: base.appending(path: "work"))
        let link = try VideoLink.parse("https://www.youtube.com/playlist?list=PLzH6n4zXuckpfMu_4Ff8E7Z1behQks5ba").get()[0]
        var seen: [Int] = [], count = 0
        // 看到第二部開始下載就停，不用整份抓完
        for try await event in engine.download(link, options: DownloadOptions(format: .m4a, destination: base.appending(path: "out"))) {
            guard case .info(let info) = event else { continue }
            seen.append(info.itemIndex ?? 0)
            count = info.itemCount ?? 0
            if seen.count == 2 { break }
        }
        #expect(seen == [1, 2] && count > 2)
    }

    @Test(.timeLimit(.minutes(1))) func missingVideoReportsReason() async throws {
        do {
            try await Self.fetch("https://www.youtube.com/watch?v=xxxxxxxxxxx") { _, _ in }
            Issue.record("應該要失敗")
        } catch let error as DownloadError {
            #expect(error.kind == .unavailable)
        }
    }

    @Test(.timeLimit(.minutes(2))) func cancelStopsEverything() async throws {
        let base = FileManager.default.temporaryDirectory.appending(path: "vd-cancel-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let engine = DownloadEngine(tools: try await Toolset.locate().get(), workRoot: base.appending(path: "work"))
        let link = try VideoLink.parse("https://www.youtube.com/watch?v=LXb3EKWsInQ").get()[0]
        let options = DownloadOptions(quality: .best, destination: base.appending(path: "out"))
        let task = Task {
            for try await event in engine.download(link, options: options) {
                if case .progress = event { return true }
            }
            return false
        }
        let sawProgress = try await task.value
        #expect(sawProgress)
        // 離開迴圈等於取消，最多等 6 秒讓程式和暫存檔都消失
        var left = ["?"]
        for _ in 0..<30 where !left.isEmpty {
            try await Task.sleep(for: .milliseconds(200))
            left = (try? FileManager.default.contentsOfDirectory(atPath: engine.workRoot.path)) ?? []
        }
        #expect(left.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: options.destination.path))
    }
}

/// 用真實的 4K 影片測轉檔：SAMPLE=影片路徑 swift test --filter ConvertTests
@Suite("轉檔", .enabled(if: ProcessInfo.processInfo.environment["SAMPLE"] != nil))
struct ConvertTests {
    @Test(.timeLimit(.minutes(2))) func sampleBecomesH264() async throws {
        let sample = URL(filePath: ProcessInfo.processInfo.environment["SAMPLE"]!)
        let folder = FileManager.default.temporaryDirectory.appending(path: "vd-convert-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: sample.lastPathComponent)
        try FileManager.default.copyItem(at: sample, to: copy)

        let ffmpeg = FFmpeg(tools: try await Toolset.locate().get())
        let before = try await ffmpeg.probe(copy)
        #expect(!before.isH264Playable)
        let progress = Collected()
        let start = Date.now
        let result = try await ffmpeg.convertToH264(copy, probe: before) { if let value = $0 { progress.append("\(value)") } }
        let took = Date.now.timeIntervalSince(start)
        let after = try await ffmpeg.probe(result)
        let bytes = try result.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        print("轉檔 \(before.video?.codec_name ?? "") \(before.video?.width ?? 0)x\(before.video?.height ?? 0) \(before.seconds ?? 0) 秒，花了 \(took) 秒，\(bytes / 1_000_000) MB")
        #expect(after.isH264Playable)
        #expect(after.video?.width == before.video?.width && after.video?.height == before.video?.height)
        #expect(after.audio != nil)
        #expect(abs((after.seconds ?? 0) - (before.seconds ?? 0)) < 0.5)
        let values = progress.all.compactMap(Double.init)
        #expect(values.count > 3 && values == values.sorted() && (values.last ?? 0) > 0.9)
    }
}
