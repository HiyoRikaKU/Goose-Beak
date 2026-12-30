// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "VideoDownloader",
    defaultLocalization: "zh-Hant",
    platforms: [.macOS(.v15)],
    targets: [
        // 不含介面的下載核心，可以單獨測試
        .target(name: "DownloaderCore"),
        .executableTarget(name: "VideoDownloader", dependencies: ["DownloaderCore"]),
        .testTarget(name: "DownloaderCoreTests", dependencies: ["DownloaderCore"]),
        .testTarget(name: "VideoDownloaderTests", dependencies: ["VideoDownloader", "DownloaderCore"]),
    ]
)
