import Foundation

public enum MediaFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case mp4, mp3, m4a

    public var id: String { rawValue }
    public var isAudio: Bool { self != .mp4 }
}

public enum Quality: Int, CaseIterable, Codable, Sendable, Identifiable {
    case best = 0
    case p2160 = 2160
    case p1440 = 1440
    case p1080 = 1080
    case p720 = 720
    case p480 = 480

    public var id: Int { rawValue }
}

public enum VideoCodecPolicy: String, CaseIterable, Codable, Sendable, Identifiable {
    /// 一律輸出 H.264，來源不是 H.264 時用 ffmpeg 轉檔
    case h264
    /// 保留網站提供的編碼，不轉檔
    case original

    public var id: String { rawValue }
}

public enum CookieSource: String, CaseIterable, Codable, Sendable, Identifiable {
    case none, safari, chrome, brave, edge, firefox

    public var id: String { rawValue }
}

public struct DownloadOptions: Codable, Sendable, Equatable {
    public var format: MediaFormat
    public var quality: Quality
    public var codec: VideoCodecPolicy
    public var cookies: CookieSource
    public var destination: URL

    public init(
        format: MediaFormat = .mp4,
        quality: Quality = .p1080,
        codec: VideoCodecPolicy = .h264,
        cookies: CookieSource = .none,
        destination: URL
    ) {
        self.format = format
        self.quality = quality
        self.codec = codec
        self.cookies = cookies
        self.destination = destination
    }
}

public struct MediaInfo: Codable, Sendable, Equatable {
    public var id: String?
    public var title: String?
    public var uploader: String?
    public var duration: Double?
    public var thumbnail: URL?
    public var itemIndex: Int?
    public var itemCount: Int?

    enum CodingKeys: String, CodingKey {
        case id, title, uploader, duration, thumbnail
        case itemIndex = "playlist_index"
        case itemCount = "n_entries"
    }

    public init(
        id: String? = nil, title: String? = nil, uploader: String? = nil, duration: Double? = nil,
        thumbnail: URL? = nil, itemIndex: Int? = nil, itemCount: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.uploader = uploader
        self.duration = duration
        self.thumbnail = thumbnail
        self.itemIndex = itemIndex
        self.itemCount = itemCount
    }

    /// 網站偶爾會給不合格的網址，個別欄位壞掉時略過，不讓整筆資料失敗
    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try? box.decodeIfPresent(String.self, forKey: .id)
        title = try? box.decodeIfPresent(String.self, forKey: .title)
        uploader = try? box.decodeIfPresent(String.self, forKey: .uploader)
        duration = try? box.decodeIfPresent(Double.self, forKey: .duration)
        thumbnail = (try? box.decodeIfPresent(String.self, forKey: .thumbnail)).flatMap { URL(string: $0) }
        itemIndex = try? box.decodeIfPresent(Int.self, forKey: .itemIndex)
        itemCount = try? box.decodeIfPresent(Int.self, forKey: .itemCount)
    }
}

public struct ProgressSnapshot: Sendable, Equatable {
    /// 0 到 1，算不出總量時為 nil
    public var fraction: Double?
    public var downloadedBytes: Int64
    public var totalBytes: Int64?
    public var bytesPerSecond: Double?
    public var secondsLeft: Double?

    public init(
        fraction: Double? = nil, downloadedBytes: Int64 = 0, totalBytes: Int64? = nil,
        bytesPerSecond: Double? = nil, secondsLeft: Double? = nil
    ) {
        self.fraction = fraction
        self.downloadedBytes = downloadedBytes
        self.totalBytes = totalBytes
        self.bytesPerSecond = bytesPerSecond
        self.secondsLeft = secondsLeft
    }
}

public enum DownloadEvent: Sendable, Equatable {
    case info(MediaInfo)
    case progress(ProgressSnapshot)
    /// ffmpeg 合併影像與聲音，或取出聲音
    case processing
    /// ffmpeg 轉成 H.264，附進度
    case converting(Double?)
    case finished(files: [URL], failedItems: Int)
}
