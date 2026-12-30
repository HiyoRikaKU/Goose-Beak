#if DEBUG
import AppKit
import DownloaderCore
import SwiftUI

/// 開發用：用假資料產生 README 的截圖，由 scripts/make_screenshots.sh 執行
@MainActor
enum Demo {
    static var isRequested: Bool {
        UserDefaults.standard.bool(forKey: "demo") && UserDefaults.standard.string(forKey: "dataFolder") != nil
    }

    private static let samples: [(key: String, title: String, uploader: String, seconds: Double, megabytes: Int, format: MediaFormat, quality: Quality)] = [
        ("coast", "東北角海岸線一日單車", "小島慢行", 1122, 214, .mp4, .p1080),
        ("city", "Video by taipei.night", "taipei.night", 32, 24, .mp4, .p1080),
        ("cook", "番茄燉牛肉的三個步驟", "週末廚房", 725, 17, .mp3, .p1080),
        ("hill", "合歡山日出縮時", "山裡的人", 258, 312, .mp4, .p2160),
        ("cat", "Video by mochi.the.cat", "mochi.the.cat", 21, 48, .mp4, .p1080),
        ("sea", "龍洞灣潛水第一次", "小島慢行", 587, 128, .mp4, .p1080),
    ]

    /// 在 DownloadStore 讀取紀錄之前，先寫好假的紀錄和檔案
    static func prepare() {
        let folder = AppPaths.support.appending(path: "Files", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let jobs = samples.map { sample in
            let file = folder.appending(path: "\(sample.key).\(sample.format.rawValue)")
            FileManager.default.createFile(atPath: file.path(percentEncoded: false), contents: nil)
            // 只設定長度，不會真的佔用空間
            try? FileHandle(forWritingTo: file).truncate(atOffset: UInt64(sample.megabytes) * 1_000_000)
            let link = VideoLink(site: .youtube, url: URL(string: "https://youtu.be/\(sample.key)")!, key: sample.key)
            return DownloadJob(
                link: link,
                options: DownloadOptions(format: sample.format, quality: sample.quality, destination: folder),
                info: MediaInfo(title: sample.title, uploader: sample.uploader, duration: sample.seconds),
                state: .finished(files: [file], failedItems: 0)
            )
        }
        HistoryFile().save(jobs)
    }

    static func run(_ store: DownloadStore) {
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            NSApp.windows.forEach { $0.orderOut(nil) }
            store.jobs[0].state = .downloading(.init(fraction: 0.4, downloadedBytes: 86_000_000, totalBytes: 214_000_000, secondsLeft: 13))
            store.jobs[1].state = .converting(0.64)
            store.jobs[2].state = .waiting

            let clipboard = ClipboardLink(changeCount: { 1 }, readText: { nil })
            let main = window(MainView().environment(store).environment(store.settings), title: "鵝嘴")
            main.setContentSize(NSSize(width: 920, height: 588))
            let panel = window(MenuBarPanel(clipboard: clipboard).environment(store).environment(store.settings), title: nil)
            for (name, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
                NSApp.appearance = NSAppearance(named: appearance)
                try? await Task.sleep(for: .seconds(1.5))
                compose(main, panel, name: name)
            }
            exit(0)
        }
    }

    private static func window(_ view: some View, title: String?) -> NSWindow {
        let controller = NSHostingController(rootView: view)
        controller.sceneBridgingOptions = [.toolbars]
        let window = ActiveLookingWindow(contentViewController: controller)
        window.styleMask = title == nil ? [.borderless] : [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        window.title = title ?? ""
        if title == nil {
            window.isOpaque = false
            window.backgroundColor = .clear
            window.contentView?.wantsLayer = true
            window.contentView?.layer?.cornerRadius = 20
            window.contentView?.layer?.masksToBounds = true
            window.contentView?.layer?.backgroundColor = nil
        }
        window.orderFrontRegardless()
        return window
    }

    /// 由系統擷取這個 app 自己的視窗，玻璃效果才畫得出來。擷取自己的視窗不需要螢幕錄製權限
    private static func capture(_ window: NSWindow) -> CGImage? {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        // 8 = 只取這個視窗，1 = 不含陰影範圍
        return unsafeBitCast(symbol, to: Capture.self)(.null, 8, UInt32(window.windowNumber), 1)?.takeRetainedValue()
    }

    /// 把主視窗和小視窗排在同一張圖上
    private static func compose(_ main: NSWindow, _ panel: NSWindow, name: String) {
        guard let mainImage = capture(main), let panelImage = capture(panel) else { return }
        let dark = name == "dark"
        let size = CGSize(width: 1400, height: 700), scale: CGFloat = 1.5
        guard let context = CGContext(
            data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }
        context.scaleBy(x: scale, y: scale)
        // 圖示的藍色
        let colors = dark ? [CGColor(srgbRed: 0.08, green: 0.33, blue: 0.68, alpha: 1), CGColor(srgbRed: 0.05, green: 0.16, blue: 0.34, alpha: 1)]
            : [CGColor(srgbRed: 0.86, green: 0.91, blue: 0.98, alpha: 1), CGColor(srgbRed: 0.62, green: 0.74, blue: 0.92, alpha: 1)]
        context.addPath(CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: 28, cornerHeight: 28, transform: nil))
        context.clip()
        context.drawLinearGradient(CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil)!, start: CGPoint(x: 0, y: size.height), end: CGPoint(x: size.width, y: 0), options: [])
        context.setShadow(offset: CGSize(width: 0, height: -14), blur: 44, color: CGColor(gray: 0, alpha: 0.45))
        context.interpolationQuality = .high
        let mainSize = main.frame.size, panelSize = panel.frame.size
        context.draw(mainImage, in: CGRect(x: 36, y: (size.height - mainSize.height) / 2, width: mainSize.width, height: mainSize.height))
        let panelRect = CGRect(x: size.width - panelSize.width - 36, y: size.height - panelSize.height - 56, width: panelSize.width, height: panelSize.height)
        // 小視窗平常疊在系統的毛玻璃上，這裡補一塊底
        context.setFillColor(dark ? CGColor(gray: 0.13, alpha: 1) : CGColor(gray: 0.97, alpha: 1))
        context.addPath(CGPath(roundedRect: panelRect, cornerWidth: 20, cornerHeight: 20, transform: nil))
        context.fillPath()
        context.setShadow(offset: .zero, blur: 0, color: nil)
        context.draw(panelImage, in: panelRect)
        guard let image = context.makeImage() else { return }
        let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        try? data?.write(to: AppPaths.support.appending(path: "screenshot-\(name).png"))
    }
}

/// app 在背景執行也畫成使用中的樣子，截圖時不用搶焦點
private final class ActiveLookingWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    @objc(_hasActiveAppearance) func hasActiveAppearance() -> Bool { true }
    @objc(_hasKeyAppearance) func hasKeyAppearance() -> Bool { true }
    @objc(_hasMainAppearance) func hasMainAppearance() -> Bool { true }
}
#endif
