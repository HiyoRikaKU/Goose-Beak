import AppKit
import DownloaderCore
import ImageIO

/// 縮圖存在自己的資料夾，因為 Instagram 的縮圖網址過幾天就會失效
@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()

    private let folder: URL
    private var memory: [String: NSImage] = [:]

    init(folder: URL = AppPaths.support.appending(path: "Thumbnails", directoryHint: .isDirectory)) {
        self.folder = folder
    }

    func image(for key: String, remote: URL?) async -> NSImage? {
        if let image = memory[key] { return image }
        let file = file(for: key)
        guard let image = await Self.load(file: file, remote: remote) else { return nil }
        let result = NSImage(cgImage: image, size: .zero)
        memory[key] = result
        return result
    }

    func keepOnly(_ keys: Set<String>) {
        for key in memory.keys where !keys.contains(key) { memory[key] = nil }
        let names = Set(keys.map { file(for: $0).lastPathComponent })
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where !names.contains(file.lastPathComponent) { try? FileManager.default.removeItem(at: file) }
    }

    private func file(for key: String) -> URL {
        let name = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key
        return folder.appending(path: name + ".jpg")
    }

    nonisolated private static func load(file: URL, remote: URL?) async -> CGImage? {
        if let data = try? Data(contentsOf: file), let image = shrink(data) { return image }
        guard let remote, let (data, _) = try? await URLSession.shared.data(from: remote), let image = shrink(data) else { return nil }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let target = CGImageDestinationCreateWithURL(file as CFURL, "public.jpeg" as CFString, 1, nil) {
            CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
            CGImageDestinationFinalize(target)
        }
        return image
    }

    nonisolated private static func shrink(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 800,
        ] as CFDictionary)
    }
}
