import Foundation

public struct DownloadError: Error, Equatable, Sendable, Codable {
    public enum Kind: String, Sendable, Codable {
        case needsLogin, privateVideo, unavailable, ageRestricted, regionBlocked
        case noVideo, noAudio, live, rateLimited, network, forbidden
        case cookiesUnreadable, diskFull, folderUnwritable, convertFailed, unknown
    }

    public let kind: Kind
    /// yt-dlp 或 ffmpeg 的原始訊息，給「拷貝錯誤訊息」用
    public let detail: String

    public init(_ kind: Kind, detail: String = "") {
        self.kind = kind
        self.detail = detail
    }

    /// 由 yt-dlp 的錯誤輸出判斷原因，順序有意義：越明確的越前面
    static func classify(_ lines: [String]) -> DownloadError {
        let errors = lines.filter { $0.hasPrefix("ERROR:") }
        let detail = (errors.isEmpty ? lines.suffix(3) : errors[...]).joined(separator: "\n")
        let text = detail.lowercased()
        let rules: [(Kind, [String])] = [
            (.diskFull, ["no space left on device"]),
            (.cookiesUnreadable, ["could not find", "cookies database", "operation not permitted", "failed to decrypt", "cookies.binarycookies"]),
            (.ageRestricted, ["confirm your age", "age-restricted", "inappropriate for some users"]),
            (.needsLogin, ["not a bot", "login required", "log in", "logged-in", "logged in", "use --cookies", "empty media response", "requires authentication", "members-only", "join this channel"]),
            (.privateVideo, ["private video", "video is private", "this post is private", "account is private"]),
            (.regionBlocked, ["not available in your country", "geo restrict", "geo-restrict", "blocked it in your country"]),
            (.live, ["live event will begin", "premieres in", "is_live", "does not pass filter"]),
            (.rateLimited, ["http error 429", "too many requests", "rate-limit", "rate limit"]),
            (.noVideo, ["no video formats found", "there is no video in this post", "no video in this post", "requested format is not available"]),
            (.noAudio, ["unable to obtain file audio codec"]),
            (.unavailable, ["video unavailable", "video is unavailable", "has been removed", "http error 404", "not found", "no longer available", "account associated with this video has been terminated", "does not exist"]),
            (.forbidden, ["http error 403", "forbidden"]),
            (.network, ["unable to download", "timed out", "failed to resolve", "nodename nor servname", "network is unreachable", "connection", "temporary failure", "ssl"]),
        ]
        let kind = rules.first { rule in rule.1.contains { text.contains($0) } }?.0 ?? .unknown
        return DownloadError(kind, detail: detail)
    }
}
