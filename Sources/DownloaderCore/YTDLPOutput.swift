import Foundation

/// yt-dlp 的輸出格式：每一行用 @ 開頭的代號區分，避免和一般訊息混在一起
enum YTDLPLine: Equatable {
    case info(MediaInfo)
    /// 這部影片要抓的每一段串流和大小，單一檔案時是空的
    case parts([Part])
    case progress(formatID: String, downloaded: Int64, total: Int64?, speed: Double?, eta: Double?)
    case partFinished(formatID: String, downloaded: Int64)
    case postprocess(name: String, started: Bool)
    case output(String)
    case other(String)

    struct Part: Equatable, Decodable {
        var id: String
        var size: Int64?

        enum CodingKeys: String, CodingKey {
            case id = "format_id"
            case size = "filesize"
            case approximate = "filesize_approx"
        }

        init(id: String, size: Int64?) {
            self.id = id
            self.size = size
        }

        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: CodingKeys.self)
            id = try box.decode(String.self, forKey: .id)
            let exact = try? box.decodeIfPresent(Double.self, forKey: .size)
            let rough = try? box.decodeIfPresent(Double.self, forKey: .approximate)
            size = (exact ?? rough).map { Int64($0) }
        }
    }

    static let infoTemplate = "%(.{id,title,uploader,duration,thumbnail,playlist_index,n_entries})j"

    static let arguments = [
        "--newline", "--progress", "--progress-delta", "0.2",
        "--progress-template", "download:@P %(info.format_id)s %(progress.status)s %(progress.downloaded_bytes)s %(progress.total_bytes)s %(progress.total_bytes_estimate)s %(progress.speed)s %(progress.eta)s",
        "--progress-template", "postprocess:@S %(progress.postprocessor)s %(progress.status)s",
        "--print", "before_dl:@M \(infoTemplate)",
        "--print", "before_dl:@F %(requested_formats.:.{format_id,filesize,filesize_approx})j",
        "--print", "after_move:@O %(filepath)s",
    ]

    init(_ line: String) {
        guard line.count > 3, line.hasPrefix("@") else {
            self = .other(line)
            return
        }
        let body = String(line.dropFirst(3))
        switch line.prefix(3) {
        case "@M ":
            guard let info = try? JSONDecoder().decode(MediaInfo.self, from: Data(body.utf8)) else { break }
            self = .info(info)
            return
        case "@F ":
            self = .parts((try? JSONDecoder().decode([Part].self, from: Data(body.utf8))) ?? [])
            return
        case "@O ":
            self = .output(body)
            return
        case "@S ":
            let words = body.split(separator: " ")
            guard words.count == 2 else { break }
            self = .postprocess(name: String(words[0]), started: words[1] == "started")
            return
        case "@P ":
            // 格式代號理論上不含空白，但仍從尾端數回來比較穩
            let words = body.split(separator: " ").map(String.init)
            guard words.count >= 7 else { break }
            let tail = Array(words.suffix(6))
            let id = words.dropLast(6).joined(separator: " ")
            let downloaded = Double(tail[1]).map { Int64($0) } ?? 0
            if tail[0] == "finished" {
                self = .partFinished(formatID: id, downloaded: downloaded)
            } else {
                let total = (Double(tail[2]) ?? Double(tail[3])).map { Int64($0) }
                self = .progress(formatID: id, downloaded: downloaded, total: total, speed: Double(tail[4]), eta: Double(tail[5]))
            }
            return
        default:
            break
        }
        self = .other(line)
    }
}

/// 影像和聲音是分開下載的，這裡把兩段合成一條不會倒退的進度
struct ProgressTracker {
    private var parts: [YTDLPLine.Part] = []
    private var finished: [String: Int64] = [:]
    private var best: Double = 0

    mutating func startItem() {
        self = ProgressTracker()
    }

    mutating func setParts(_ parts: [YTDLPLine.Part]) {
        self.parts = parts
    }

    mutating func finish(_ id: String, bytes: Int64) {
        finished[id] = bytes
    }

    mutating func update(id: String, downloaded: Int64, total: Int64?, speed: Double?, eta: Double?) -> ProgressSnapshot {
        let done = finished.filter { $0.key != id }.values.reduce(0, +) + downloaded
        var all: Int64?
        if parts.count > 1 {
            // 每一段都知道大小才能算總量
            let sizes = parts.map { part in finished[part.id] ?? (part.id == id ? total ?? part.size : part.size) }
            if !sizes.contains(where: { $0 == nil }) { all = sizes.compactMap { $0 }.reduce(0, +) }
        } else {
            all = total
        }

        var fraction: Double?
        if let all, all > 0 {
            fraction = Double(done) / Double(all)
        } else if parts.count > 1, let total, total > 0 {
            // 不知道總大小時，影像算九成、聲音算一成
            let position = finished.keys.contains { $0 != id } ? 1 : 0
            let here = Double(downloaded) / Double(total)
            fraction = position == 0 ? here * 0.9 : 0.9 + here * 0.1
        }
        if let value = fraction {
            best = max(best, min(value, 1))
            fraction = best
        }
        var left = eta
        if let all, let speed, speed > 0 { left = max(0, Double(all - done) / speed) }
        return ProgressSnapshot(fraction: fraction, downloadedBytes: done, totalBytes: all, bytesPerSecond: speed, secondsLeft: left)
    }
}
