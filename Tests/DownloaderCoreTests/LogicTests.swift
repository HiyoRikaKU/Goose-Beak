import Foundation
import Testing
@testable import DownloaderCore

@Suite("連結解析")
struct LinkTests {
    @Test(arguments: [
        ("https://www.youtube.com/watch?v=jNQXAC9IVRw", "youtube:jNQXAC9IVRw"),
        ("https://youtu.be/jNQXAC9IVRw?si=abc", "youtube:jNQXAC9IVRw"),
        ("https://m.youtube.com/watch?app=desktop&v=jNQXAC9IVRw&list=PL1", "youtube:jNQXAC9IVRw"),
        ("https://music.youtube.com/watch?v=jNQXAC9IVRw", "youtube:jNQXAC9IVRw"),
        ("https://www.youtube.com/shorts/abcDEF12345", "youtube:abcDEF12345"),
        ("youtube.com/live/abcDEF12345", "youtube:abcDEF12345"),
        ("https://www.youtube.com/playlist?list=PL123", "youtube-list:PL123"),
        ("https://www.instagram.com/reel/Chunk8-jurw/?igsh=xyz", "instagram:Chunk8-jurw"),
        ("https://www.instagram.com/p/BQ0eAlwhDrw/", "instagram:BQ0eAlwhDrw"),
        ("https://www.instagram.com/instagram/reel/Chunk8-jurw/", "instagram:Chunk8-jurw"),
        ("https://www.instagram.com/reels/Chunk8-jurw/", "instagram:Chunk8-jurw"),
        ("看這個https://youtu.be/jNQXAC9IVRw。", "youtube:jNQXAC9IVRw"),
    ])
    func accepts(text: String, key: String) throws {
        #expect(try VideoLink.parse(text).get().map(\.key) == [key])
    }

    @Test(arguments: [
        ("", VideoLink.Rejection.noLink),
        ("你好", .noLink),
        ("https://vimeo.com/123", .unsupportedSite),
        ("https://notyoutube.com/watch?v=abc", .unsupportedSite),
        ("https://youtube.com.evil.example/watch?v=abc", .unsupportedSite),
        ("https://www.youtube.com/", .notAVideo),
        ("https://www.youtube.com/@jawed", .notAVideo),
        ("https://www.youtube.com/watch?v=", .notAVideo),
        ("https://www.instagram.com/instagram/", .notAVideo),
        ("https://www.instagram.com/reels/audio/123/", .notAVideo),
    ])
    func rejects(text: String, reason: VideoLink.Rejection) {
        #expect(VideoLink.parse(text) == .failure(reason))
    }

    @Test func manyLinksWithoutDuplicates() throws {
        let text = """
        https://youtu.be/aaaaaaaaaaa
        https://www.youtube.com/watch?v=aaaaaaaaaaa，https://www.instagram.com/reel/bbb/
        """
        #expect(try VideoLink.parse(text).get().map(\.key) == ["youtube:aaaaaaaaaaa", "instagram:bbb"])
    }
}

@Suite("yt-dlp 輸出")
struct OutputTests {
    // 內容取自 2026-12-30 實際執行 yt-dlp 2026.12.12 的輸出
    @Test func realProgressLine() {
        #expect(YTDLPLine("@P 18 downloading 31744 629172 NA 2283068.455296821 0")
            == .progress(formatID: "18", downloaded: 31744, total: 629172, speed: 2283068.455296821, eta: 0))
    }

    @Test func realPostprocessLine() {
        #expect(YTDLPLine("@S MoveFiles started") == .postprocess(name: "MoveFiles", started: true))
    }

    @Test func infoWithMissingFields() {
        #expect(YTDLPLine(#"@M {"id": "a", "title": "T", "duration": null, "thumbnail": ""}"#)
            == .info(MediaInfo(id: "a", title: "T")))
    }

    @Test func partsFallBackToApproximateSize() {
        #expect(YTDLPLine(#"@F [{"format_id": "299", "filesize": 100}, {"format_id": "140", "filesize_approx": 20.5}]"#)
            == .parts([.init(id: "299", size: 100), .init(id: "140", size: 20)]))
    }

    @Test func ordinaryLinesPassThrough() {
        #expect(YTDLPLine("ERROR: something") == .other("ERROR: something"))
    }

    @Test func progressCombinesVideoAndAudio() {
        var tracker = ProgressTracker()
        tracker.setParts([.init(id: "v", size: 900), .init(id: "a", size: 100)])
        #expect(tracker.update(id: "v", downloaded: 450, total: 900, speed: 50, eta: 9).fraction == 0.45)
        tracker.finish("v", bytes: 900)
        let snapshot = tracker.update(id: "a", downloaded: 50, total: 100, speed: 50, eta: 1)
        #expect(snapshot.fraction == 0.95)
        #expect(snapshot.totalBytes == 1000)
        #expect(snapshot.secondsLeft == 1)
    }

    @Test func progressNeverGoesBack() {
        var tracker = ProgressTracker()
        _ = tracker.update(id: "v", downloaded: 80, total: 100, speed: nil, eta: nil)
        #expect(tracker.update(id: "v", downloaded: 80, total: 200, speed: nil, eta: nil).fraction == 0.8)
    }

    @Test func splitsLinesAcrossChunks() {
        let splitter = LineSplitter()
        let bytes = Data("影片一\n影片".utf8)
        // 故意切在中文字的位元組中間
        #expect(splitter.add(bytes.prefix(4)) == [])
        #expect(splitter.add(bytes.dropFirst(4)) == ["影片一"])
        #expect(splitter.flush() == "影片")
    }
}

@Suite("錯誤判斷")
struct ErrorTests {
    @Test(arguments: [
        // 前兩句是實際收到的訊息
        ("ERROR: [youtube] xxxxxxxxxxx: This video is unavailable", DownloadError.Kind.unavailable),
        ("ERROR: [Instagram] CXXXXXXXXXX: Instagram sent an empty media response. Check if this post is accessible in your browser without being logged-in.", .needsLogin),
        ("ERROR: [youtube] a: Sign in to confirm you’re not a bot. Use --cookies-from-browser", .needsLogin),
        ("ERROR: [youtube] a: Sign in to confirm your age. This video may be inappropriate for some users.", .ageRestricted),
        ("ERROR: [youtube] a: Private video. Sign in if you've been granted access to this video", .privateVideo),
        ("ERROR: unable to download video data: HTTP Error 403: Forbidden", .forbidden),
        ("ERROR: [youtube] a: Unable to download API page: Failed to resolve 'www.youtube.com'", .network),
        ("ERROR: Unable to open file: [Errno 28] No space left on device", .diskFull),
        ("ERROR: could not find chrome cookies database in \"/Users/x\"", .cookiesUnreadable),
        ("something odd", .unknown),
    ])
    func classifies(line: String, kind: DownloadError.Kind) {
        #expect(DownloadError.classify([line]).kind == kind)
    }
}

@Suite("檔案")
struct FileTests {
    @Test func neverOverwrites() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var names: [String] = []
        for text in ["一", "二", "三"] {
            let source = folder.appending(path: "tmp-\(text).mp4")
            try Data(text.utf8).write(to: source)
            names.append(try DownloadEngine.move(source, named: "影片 v1.2", to: folder.appending(path: "out")).lastPathComponent)
        }
        #expect(names == ["影片 v1.2.mp4", "影片 v1.2 2.mp4", "影片 v1.2 3.mp4"])
        #expect(try String(contentsOf: folder.appending(path: "out/影片 v1.2.mp4"), encoding: .utf8) == "一")
    }

    @Test func missingToolsAreReported() {
        #expect(Toolset.locate(in: ["/var/empty"]) == .failure(.init(tools: [.ytdlp, .ffmpeg, .ffprobe])))
    }

    @Test func newestCopyWins() {
        let old = URL(filePath: "/a/yt-dlp"), new = URL(filePath: "/b/yt-dlp"), broken = URL(filePath: "/c/yt-dlp")
        #expect(Toolset.newest([old, new, broken], versions: [old: "2026.08.19", new: "2026.12.12"]) == new)
        #expect(Toolset.newest([new, old], versions: [old: "2026.12.12", new: "2026.12.12"]) == new)
        #expect(Toolset.newest([old, new], versions: [old: "2026.9.1", new: "2026.10.1"]) == new)
        #expect(Toolset.newest([broken], versions: [:]) == nil)
    }

    @Test func urlCannotBecomeAnOption() throws {
        let link = try VideoLink.parse("https://youtu.be/-abcdefghij").get()[0]
        let arguments = DownloadEngine.arguments(for: link, options: .init(destination: URL(filePath: "/tmp")), work: URL(filePath: "/tmp/w"), ffmpeg: URL(filePath: "/x/ffmpeg"))
        #expect(arguments.suffix(2) == ["--", "https://youtu.be/-abcdefghij"])
    }
}
