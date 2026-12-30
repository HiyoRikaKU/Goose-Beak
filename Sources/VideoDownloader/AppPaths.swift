import DownloaderCore
import Foundation

/// app 自己的資料放在哪裡
enum AppPaths {
    /// 開發版可以用「-dataFolder 路徑」換成別的資料夾，測試時不會動到真正的紀錄和設定
    private static let override: URL? = {
        #if DEBUG
        UserDefaults.standard.string(forKey: "dataFolder").map { URL(filePath: $0, directoryHint: .isDirectory) }
        #else
        nil
        #endif
    }()

    static let support = override ?? URL.applicationSupportDirectory.appending(path: "VideoDownloader", directoryHint: .isDirectory)
    static let work = override?.appending(path: "Work", directoryHint: .isDirectory) ?? DownloadEngine.defaultWorkRoot

    static var defaults: UserDefaults {
        guard override != nil, let suite = UserDefaults(suiteName: "com.hiyori.videodownloader.development") else { return .standard }
        return suite
    }
}
