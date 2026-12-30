import AppKit
import DownloaderCore
import Observation

/// 選單列小視窗上方「剪貼簿裡的連結」
@MainActor @Observable
final class ClipboardLink {
    struct Offer {
        let links: [VideoLink]
        var info: MediaInfo?
        var error: DownloadError?
        var isReading = false
    }

    private(set) var offer: Offer?

    @ObservationIgnored private let changeCount: @MainActor () -> Int
    @ObservationIgnored private let readText: @MainActor () async -> String?
    @ObservationIgnored private var seenChange: Int?
    @ObservationIgnored private var reading: Task<Void, Never>?

    init(
        changeCount: @escaping @MainActor () -> Int = { NSPasteboard.general.changeCount },
        readText: @escaping @MainActor () async -> String? = { await ClipboardLink.linkText(from: .general) }
    ) {
        self.changeCount = changeCount
        self.readText = readText
    }

    /// 每次打開小視窗時呼叫，剪貼簿沒變就不重讀
    func refresh(_ store: DownloadStore) async {
        guard store.settings.offersClipboardLink else {
            dismiss()
            return
        }
        let change = changeCount()
        guard change != seenChange else { return }
        seenChange = change
        dismiss()
        guard let text = await readText(), case .success(let links) = VideoLink.parse(text) else { return }
        offer = Offer(links: links)
        guard let engine = store.engine else { return }
        offer?.isReading = true
        let cookies = store.settings.cookies
        reading = Task {
            let result: Result<MediaInfo, Error>
            do { result = .success(try await engine.info(for: links[0], cookies: cookies)) } catch { result = .failure(error) }
            guard !Task.isCancelled, offer?.links == links else { return }
            offer?.isReading = false
            switch result {
            case .success(let info): offer?.info = info
            case .failure(let error): offer?.error = error as? DownloadError
            }
        }
    }

    func dismiss() {
        reading?.cancel()
        reading = nil
        offer = nil
    }

    func download(with store: DownloadStore) {
        guard let offer else { return }
        store.add(offer.links, info: offer.info)
        dismiss()
    }

    /// macOS 會在 app 讀剪貼簿時詢問使用者，所以先用不會詢問的偵測功能確認裡面有連結
    static func linkText(from name: NSPasteboard.Name) async -> String? {
        if #available(macOS 15.4, *) {
            let found = try? await NSPasteboard(name: name).detectedPatterns(for: [\.probableWebURL, \.links])
            guard let found, !found.isEmpty else { return nil }
        }
        return NSPasteboard(name: name).string(forType: .string)
    }
}
