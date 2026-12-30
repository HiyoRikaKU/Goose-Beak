import Foundation

struct MediaProbe: Decodable, Equatable {
    struct Stream: Decodable, Equatable {
        var codec_type: String?
        var codec_name: String?
        var codec_tag_string: String?
        var pix_fmt: String?
        var width: Int?
        var height: Int?
        var avg_frame_rate: String?
        var disposition: [String: Int]?
    }

    struct Format: Decodable, Equatable {
        var duration: String?
        var bit_rate: String?
    }

    var streams: [Stream]
    var format: Format?

    /// 封面圖在 ffprobe 裡也算影像串流，要排除
    var video: Stream? { streams.first { $0.codec_type == "video" && $0.disposition?["attached_pic"] != 1 } }
    var audio: Stream? { streams.first { $0.codec_type == "audio" } }
    var seconds: Double? { format?.duration.flatMap(Double.init) }

    var isH264Playable: Bool {
        guard let video else { return true }
        let videoOK = video.codec_name == "h264" && ["yuv420p", "yuvj420p"].contains(video.pix_fmt ?? "yuv420p")
        let audioOK = audio.map { ["aac", "mp3", "alac", "ac3"].contains($0.codec_name ?? "") } ?? true
        return videoOK && audioOK
    }

    /// 依畫面大小估碼率（1080p30 約 7 Mbps，4K60 約 36 Mbps），並以來源碼率的 2.5 倍為上限，免得小檔案越轉越大
    var targetBitrate: Int {
        let width = Double(video?.width ?? 1920), height = Double(video?.height ?? 1080)
        var fps = 30.0
        if let rate = video?.avg_frame_rate?.split(separator: "/").compactMap({ Double($0) }), rate.count == 2, rate[1] > 0, rate[0] > 0 {
            fps = min(max(rate[0] / rate[1], 15), 60)
        }
        // 畫面越大，每個像素需要的資料越少
        let pixels = width * height * fps, fullHD = 1920.0 * 1080 * 30
        var value = pixels * 0.11 * pow(min(1, fullHD / pixels), 0.2)
        if let source = format?.bit_rate.flatMap(Double.init), source > 0 { value = min(value, source * 2.5) }
        return Int(min(max(value, 1_000_000), 60_000_000))
    }
}

struct FFmpeg: Sendable {
    let tools: Toolset

    func probe(_ file: URL) async throws -> MediaProbe {
        let lines = Collected()
        let code = try await ChildProcess().run(
            tools.ffprobe,
            ["-v", "error", "-show_streams", "-show_format", "-of", "json", file.path(percentEncoded: false)],
            environment: tools.environment
        ) { source, line in
            if source == .out { lines.append(line) }
        }
        guard code == 0, let probe = try? JSONDecoder().decode(MediaProbe.self, from: Data(lines.all.joined(separator: "\n").utf8)) else {
            throw DownloadError(.convertFailed, detail: "ffprobe 無法讀取 \(file.lastPathComponent)")
        }
        return probe
    }

    /// 轉成 H.264 + AAC 的 mp4，先用硬體編碼，失敗再用軟體編碼
    func convertToH264(_ file: URL, probe: MediaProbe, onProgress: @escaping @Sendable (Double?) -> Void) async throws -> URL {
        let output = file.deletingLastPathComponent().appending(path: "converted-\(UUID().uuidString).mp4")
        let hardware = ["-c:v", "h264_videotoolbox", "-b:v", "\(probe.targetBitrate)", "-pix_fmt", "yuv420p"]
        let software = ["-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-pix_fmt", "yuv420p"]
        var lastError = DownloadError(.convertFailed)
        for encoder in [hardware, software] {
            do {
                try await convert(file, to: output, encoder: encoder, probe: probe, onProgress: onProgress)
                return output
            } catch let error as DownloadError {
                try? FileManager.default.removeItem(at: output)
                lastError = error
                if error.kind == .diskFull { break }
            }
        }
        throw lastError
    }

    private func convert(_ file: URL, to output: URL, encoder: [String], probe: MediaProbe, onProgress: @escaping @Sendable (Double?) -> Void) async throws {
        let copyAudio = ["aac", "mp3", "alac", "ac3"].contains(probe.audio?.codec_name ?? "")
        let arguments = ["-hide_banner", "-nostdin", "-y", "-v", "error", "-progress", "pipe:1", "-i", file.path(percentEncoded: false), "-map", "0:V:0", "-map", "0:a:0?", "-map_metadata", "0"]
            + encoder
            + ["-tag:v", "avc1"]
            + (copyAudio ? ["-c:a", "copy"] : ["-c:a", "aac", "-b:a", "192k"])
            + ["-movflags", "+faststart", output.path(percentEncoded: false)]
        let errors = Collected()
        let seconds = probe.seconds
        // 結尾時 ffmpeg 回報的時間會稍微倒退，只取最大值
        let furthest = Furthest()
        onProgress(seconds == nil ? nil : 0)
        let code = try await ChildProcess().run(tools.ffmpeg, arguments, environment: tools.environment) { source, line in
            if source == .err {
                errors.append(line)
            } else if line.hasPrefix("out_time_us="), let seconds, seconds > 0, let now = Double(line.dropFirst("out_time_us=".count)) {
                onProgress(furthest.advance(to: min(max(now / 1_000_000 / seconds, 0), 1)))
            }
        }
        guard code == 0 else {
            let detail = errors.all.suffix(5).joined(separator: "\n")
            throw DownloadError(detail.lowercased().contains("no space left") ? .diskFull : .convertFailed, detail: detail)
        }
    }
}

private final class Furthest: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0.0

    func advance(to next: Double) -> Double {
        lock.withLock {
            value = max(value, next)
            return value
        }
    }
}
