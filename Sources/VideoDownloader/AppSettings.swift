import DownloaderCore
import Foundation
import Observation

/// 存在 UserDefaults 的偏好設定
@MainActor @Observable
final class AppSettings {
    var format: MediaFormat { didSet { defaults.set(format.rawValue, forKey: "format") } }
    var quality: Quality { didSet { defaults.set(quality.rawValue, forKey: "quality") } }
    var codec: VideoCodecPolicy { didSet { defaults.set(codec.rawValue, forKey: "codec") } }
    var cookies: CookieSource { didSet { defaults.set(cookies.rawValue, forKey: "cookies") } }
    var folder: URL { didSet { defaults.set(folder.path(percentEncoded: false), forKey: "folder") } }
    var parallelDownloads: Int { didSet { defaults.set(parallelDownloads, forKey: "parallelDownloads") } }

    var showsMenuBarIcon: Bool { didSet { defaults.set(showsMenuBarIcon, forKey: "showsMenuBarIcon") } }
    var offersClipboardLink: Bool { didSet { defaults.set(offersClipboardLink, forKey: "offersClipboardLink") } }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        format = defaults.string(forKey: "format").flatMap(MediaFormat.init) ?? .mp4
        quality = (defaults.object(forKey: "quality") as? Int).flatMap(Quality.init) ?? .p1080
        codec = defaults.string(forKey: "codec").flatMap(VideoCodecPolicy.init) ?? .h264
        cookies = defaults.string(forKey: "cookies").flatMap(CookieSource.init) ?? .none
        folder = defaults.string(forKey: "folder").map { URL(filePath: $0, directoryHint: .isDirectory) } ?? .downloadsDirectory
        let parallel = defaults.integer(forKey: "parallelDownloads")
        parallelDownloads = (1...5).contains(parallel) ? parallel : 2
        showsMenuBarIcon = defaults.object(forKey: "showsMenuBarIcon") as? Bool ?? true
        offersClipboardLink = defaults.object(forKey: "offersClipboardLink") as? Bool ?? true
    }

    var options: DownloadOptions {
        DownloadOptions(format: format, quality: quality, codec: codec, cookies: cookies, destination: folder)
    }

    var folderName: String { FileManager.default.displayName(atPath: folder.path(percentEncoded: false)) }
}
