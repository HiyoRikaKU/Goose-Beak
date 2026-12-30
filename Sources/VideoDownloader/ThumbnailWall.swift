import AppKit
import DownloaderCore
import QuickLook
import SwiftUI

/// 主視窗的縮圖牆，選取和快捷鍵的行為比照「照片」和 Finder
struct ThumbnailWall: View {
    @Environment(DownloadStore.self) private var store
    let jobs: [DownloadJob]
    @State private var selection: Set<DownloadJob.ID> = []
    /// 方向鍵和 Shift 選取的起點
    @State private var anchor: DownloadJob.ID?
    @State private var preview: URL?
    @FocusState private var focused: Bool

    private static let spacing: CGFloat = 24
    private static let margin: CGFloat = 28
    private static let smallestTile: CGFloat = 200

    var body: some View {
        GeometryReader { area in
            let columns = Self.columnCount(for: area.size.width)
            ScrollViewReader { scroller in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.spacing, alignment: .top), count: columns), spacing: 22) {
                        ForEach(jobs) { tile($0) }
                    }
                    .padding(.horizontal, Self.margin)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: area.size.height, alignment: .top)
                    .contentShape(.rect)
                    .onTapGesture {
                        selection = []
                        focused = true
                    }
                }
                .focusable()
                .focusEffectDisabled()
                .focused($focused)
                .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                    move(press.key, columns: columns, extending: press.modifiers.contains(.shift), scroller)
                }
                .onKeyPress(.space) { togglePreview() }
                .onKeyPress(.return) {
                    guard !selection.isEmpty else { return .ignored }
                    selected.forEach(store.open)
                    return .handled
                }
                .onDeleteCommand(perform: selection.isEmpty ? nil : { store.remove(selection) })
                .onCommand(#selector(NSResponder.selectAll(_:))) { selection = Set(jobs.map(\.id)) }
            }
        }
        .quickLookPreview($preview)
        .onChange(of: jobs.map(\.id)) { _, ids in selection.formIntersection(ids) }
    }

    static func columnCount(for width: CGFloat) -> Int {
        max(1, Int((width - margin * 2 + spacing) / (smallestTile + spacing)))
    }

    private var selected: [DownloadJob] { jobs.filter { selection.contains($0.id) } }

    @ViewBuilder private func tile(_ job: DownloadJob) -> some View {
        let tile = DownloadTile(job: job, isSelected: selection.contains(job.id))
            .simultaneousGesture(TapGesture(count: 2).onEnded { store.open(job) })
            .onTapGesture { click(job) }
            .contextMenu { JobMenu(jobs: selection.contains(job.id) ? selected : [job]) }
        // 完成的項目可以把檔案拖到 Finder 或其他 app
        if let file = job.existingFiles.first {
            tile.draggable(file)
        } else {
            tile
        }
    }

    private func click(_ job: DownloadJob) {
        focused = true
        let keys = NSEvent.modifierFlags
        if keys.contains(.command) {
            selection.formSymmetricDifference([job.id])
            anchor = job.id
        } else if keys.contains(.shift), let from = index(of: anchor), let to = index(of: job.id) {
            selection = Set(jobs[min(from, to)...max(from, to)].map(\.id))
        } else {
            selection = [job.id]
            anchor = job.id
        }
    }

    private func index(of id: DownloadJob.ID?) -> Int? {
        id.flatMap { id in jobs.firstIndex { $0.id == id } }
    }

    private func move(_ key: KeyEquivalent, columns: Int, extending: Bool, _ scroller: ScrollViewProxy) -> KeyPress.Result {
        guard !jobs.isEmpty else { return .ignored }
        let step = switch key {
        case .leftArrow: -1
        case .rightArrow: 1
        case .upArrow: -columns
        default: columns
        }
        let current = selection.isEmpty ? nil : index(of: anchor)
        let target = current.map { $0 + step } ?? 0
        guard jobs.indices.contains(target) else { return .handled }
        let id = jobs[target].id
        selection = extending ? selection.union([id]) : [id]
        anchor = id
        scroller.scrollTo(id)
        return .handled
    }

    private func togglePreview() -> KeyPress.Result {
        guard let file = selected.flatMap(\.existingFiles).first else { return .ignored }
        preview = preview == nil ? file : nil
        return .handled
    }
}

/// 項目的右鍵選單
struct JobMenu: View {
    @Environment(DownloadStore.self) private var store
    let jobs: [DownloadJob]

    var body: some View {
        if jobs.contains(where: { !$0.existingFiles.isEmpty }) {
            Button("打開") { jobs.forEach(store.open) }
            Button("在 Finder 中顯示") { store.reveal(jobs) }
            Divider()
        }
        if jobs.contains(where: { !$0.isSettled }) {
            Button("停止") { jobs.filter { !$0.isSettled }.forEach(store.cancel) }
        }
        if jobs.contains(where: \.isSettled) {
            Button("重新下載") { jobs.filter(\.isSettled).forEach(store.retry) }
        }
        Button("拷貝連結") { copy(jobs.map(\.link.url.absoluteString)) }
        let errors = jobs.compactMap { $0.error?.detail }.filter { !$0.isEmpty }
        if !errors.isEmpty {
            Button("拷貝錯誤訊息") { copy(errors) }
        }
        Divider()
        Button("從清單移除") { store.remove(Set(jobs.map(\.id))) }
    }

    private func copy(_ lines: [String]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }
}
