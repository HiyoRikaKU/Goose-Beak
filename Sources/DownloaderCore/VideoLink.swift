import Foundation

/// 使用者貼上的一個影片連結
public struct VideoLink: Hashable, Sendable, Codable {
    public enum Site: String, Sendable, Codable {
        case youtube, instagram
    }

    public let site: Site
    public let url: URL
    /// 同一部影片的不同網址會得到相同的 key，用來判斷重複
    public let key: String

    public init(site: Site, url: URL, key: String) {
        self.site = site
        self.url = url
        self.key = key
    }

    public enum Rejection: Error, Equatable, Sendable {
        case noLink
        case unsupportedSite
        case notAVideo
    }

    /// 從任意文字找出所有可以下載的連結
    public static func parse(_ text: String) -> Result<[VideoLink], Rejection> {
        var found: [VideoLink] = []
        var rejection = Rejection.noLink
        for token in text.split(whereSeparator: { $0.isWhitespace || "，、,\"'<>「」（）()".contains($0) }) {
            switch VideoLink.single(String(token)) {
            case .success(let link):
                if !found.contains(where: { $0.key == link.key }) { found.append(link) }
            case .failure(let reason):
                if reason != .noLink { rejection = reason }
            }
        }
        return found.isEmpty ? .failure(rejection) : .success(found)
    }

    static func single(_ raw: String) -> Result<VideoLink, Rejection> {
        // 文字裡的連結前面常黏著中文，例如「看這個https://…」
        var text = raw
        if let start = raw.range(of: "https?://", options: [.regularExpression, .caseInsensitive]) {
            text = String(raw[start.lowerBound...])
        } else if raw.range(of: "^([a-z0-9-]+\\.)*(youtube\\.com|youtu\\.be|instagram\\.com)/", options: [.regularExpression, .caseInsensitive]) != nil {
            text = "https://" + raw
        } else {
            return .failure(.noLink)
        }
        while let last = text.last, "。．！!；;".contains(last) { text.removeLast() }

        guard let parts = URLComponents(string: text), let host = parts.host?.lowercased(), let url = parts.url else {
            return .failure(.noLink)
        }
        let path = parts.path.split(separator: "/").map(String.init)

        if host == "youtu.be" {
            guard let id = path.first else { return .failure(.notAVideo) }
            return .success(VideoLink(site: .youtube, url: url, key: "youtube:\(id)"))
        }
        if host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtube-nocookie.com" || host.hasSuffix(".youtube-nocookie.com") {
            func query(_ name: String) -> String? {
                parts.queryItems?.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
            }
            switch path.first {
            case "watch":
                guard let id = query("v") else { return .failure(.notAVideo) }
                return .success(VideoLink(site: .youtube, url: url, key: "youtube:\(id)"))
            case "shorts", "live", "embed", "v":
                guard path.count > 1 else { return .failure(.notAVideo) }
                return .success(VideoLink(site: .youtube, url: url, key: "youtube:\(path[1])"))
            case "playlist":
                guard let id = query("list") else { return .failure(.notAVideo) }
                return .success(VideoLink(site: .youtube, url: url, key: "youtube-list:\(id)"))
            default:
                return .failure(.notAVideo)
            }
        }
        if host == "instagram.com" || host.hasSuffix(".instagram.com") {
            // /p/碼、/reel/碼，也可能前面多一段帳號：/帳號/reel/碼
            if let at = path.firstIndex(where: { ["p", "reel", "reels", "tv"].contains($0) }), at <= 1, path.count > at + 1 {
                let code = path[at + 1]
                guard code != "audio" else { return .failure(.notAVideo) }
                return .success(VideoLink(site: .instagram, url: url, key: "instagram:\(code)"))
            }
            if let first = path.first, ["share", "stories"].contains(first), path.count > 1 {
                return .success(VideoLink(site: .instagram, url: url, key: "instagram:\(path.joined(separator: "/"))"))
            }
            return .failure(.notAVideo)
        }
        return .failure(.unsupportedSite)
    }
}
