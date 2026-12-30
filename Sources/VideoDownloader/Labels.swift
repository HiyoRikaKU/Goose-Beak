import DownloaderCore
import Foundation

// 介面上看得到的文字集中在這裡

extension MediaFormat {
    var label: String {
        switch self {
        case .mp4: "影片（MP4）"
        case .mp3: "音訊（MP3）"
        case .m4a: "音訊（M4A）"
        }
    }
}

extension Quality {
    var label: String {
        switch self {
        case .best: "最高"
        case .p2160: "4K"
        case .p1440: "1440p"
        case .p1080: "1080p"
        case .p720: "720p"
        case .p480: "480p"
        }
    }
}

extension VideoCodecPolicy {
    var label: String {
        switch self {
        case .h264: "H.264"
        case .original: "保留原始編碼"
        }
    }
}

extension CookieSource {
    var label: String {
        switch self {
        case .none: "不使用"
        case .safari: "Safari"
        case .chrome: "Google Chrome"
        case .brave: "Brave"
        case .edge: "Microsoft Edge"
        case .firefox: "Firefox"
        }
    }

    var bundleID: String? {
        switch self {
        case .none: nil
        case .safari: "com.apple.Safari"
        case .chrome: "com.google.Chrome"
        case .brave: "com.brave.Browser"
        case .edge: "com.microsoft.edgemac"
        case .firefox: "org.mozilla.firefox"
        }
    }
}

extension VideoLink.Site {
    var label: String {
        switch self {
        case .youtube: "YouTube"
        case .instagram: "Instagram"
        }
    }
}

extension VideoLink.Rejection {
    var message: String {
        switch self {
        case .noLink: "找不到連結"
        case .unsupportedSite: "只支援 YouTube 和 Instagram"
        case .notAVideo: "請貼單一影片或貼文的連結"
        }
    }
}

extension DownloadError {
    var message: String {
        switch kind {
        case .needsLogin: "需要登入才能下載，請在設定選擇已登入的瀏覽器"
        case .privateVideo: "私人影片，沒有觀看權限"
        case .unavailable: "影片不存在或已移除"
        case .ageRestricted: "有年齡限制，請在設定選擇已登入的瀏覽器"
        case .regionBlocked: "這個地區無法觀看"
        case .noVideo: "這則貼文沒有影片"
        case .noAudio: "這部影片沒有聲音"
        case .live: "直播或首播結束後才能下載"
        case .rateLimited: "請求太頻繁，請稍後再試"
        case .network: "網路連線失敗"
        case .forbidden: "網站拒絕下載，請更新 yt-dlp 後再試"
        case .cookiesUnreadable: "讀不到瀏覽器的登入資料"
        case .diskFull: "磁碟空間不足"
        case .folderUnwritable: "無法寫入儲存位置"
        case .convertFailed: "ffmpeg 轉檔失敗"
        case .unknown: "下載失敗"
        }
    }

    /// 改了設定才有機會成功的錯誤
    var suggestsSettings: Bool {
        [.needsLogin, .ageRestricted, .cookiesUnreadable].contains(kind)
    }
}

enum Format {
    static func bytes(_ count: Int64) -> String {
        count.formatted(.byteCount(style: .file, allowedUnits: [.kb, .mb, .gb], spellsOutZero: false))
    }

    static func clock(_ seconds: Double) -> String {
        let duration = Duration.seconds(seconds.rounded())
        return seconds >= 3600
            ? duration.formatted(.time(pattern: .hourMinuteSecond))
            : duration.formatted(.time(pattern: .minuteSecond))
    }

    /// 剩餘時間只留一個單位，數字和中文之間空一格
    static func remaining(_ seconds: Double) -> String {
        switch seconds {
        case ..<60: "\(max(1, Int(seconds.rounded()))) 秒"
        case ..<3600: "\(Int((seconds / 60).rounded())) 分鐘"
        default: "\((seconds / 3600).formatted(.number.precision(.fractionLength(0...1)))) 小時"
        }
    }
}
