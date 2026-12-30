import DownloaderCore
import SwiftUI

/// 縮圖牆上的一格
struct DownloadTile: View {
    @Environment(DownloadStore.self) private var store
    let job: DownloadJob
    let isSelected: Bool
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            cover.padding(.bottom, 5)
            Text(job.title)
                .fontWeight(.semibold)
                .lineLimit(1)
                .help(job.title)
            statusLine
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .help(job.detail)
        }
        .contentShape(.rect)
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(job.title)，\(job.status)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var cover: some View {
        Thumbnail(job: job)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay { if dimming > 0 { Color.black.opacity(dimming) } }
            .overlay { centerButton }
            .overlay(alignment: .bottomLeading) {
                if hasFiles && isHovering {
                    CoverButton("在 Finder 中顯示", symbol: "magnifyingglass", size: 26) { store.reveal([job]) }.padding(8)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let seconds = job.info?.duration, seconds > 0 {
                    Text(Format.clock(seconds))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.65), in: .capsule)
                        .padding(8)
                }
            }
            .clipShape(.rect(cornerRadius: 10))
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 14).strokeBorder(Color.accentColor, lineWidth: 3).padding(-6)
                }
            }
    }

    private var hasFiles: Bool { !job.existingFiles.isEmpty }

    private var dimming: Double {
        if !job.isSettled { return 0.5 }
        if hasFiles { return isHovering ? 0.2 : 0 }
        return job.info?.thumbnail == nil ? 0 : 0.5
    }

    @ViewBuilder private var centerButton: some View {
        if !job.isSettled {
            Button { store.cancel(job) } label: {
                ProgressRing(fraction: job.fraction, isWaiting: job.isWaiting)
            }
            .buttonStyle(.plain)
            .help("停止")
            .accessibilityLabel("停止")
        } else if !hasFiles {
            CoverButton("重新下載", symbol: "arrow.clockwise", size: 44) { store.retry(job) }
        } else if isHovering {
            CoverButton("打開", symbol: "play.fill", size: 44) { store.open(job) }
        }
    }

    @ViewBuilder private var statusLine: some View {
        if let error = job.error {
            HStack(spacing: 5) {
                ProblemLabel(text: error.message).labelStyle(.titleAndIcon)
                if error.suggestsSettings {
                    SettingsLink { Text("打開設定") }.buttonStyle(.link)
                }
            }
        } else {
            Text(job.status)
        }
    }
}

/// 縮圖上的白色圓形按鈕
private struct CoverButton: View {
    let title: String
    let symbol: String
    let size: CGFloat
    let action: () -> Void

    init(_ title: String, symbol: String, size: CGFloat, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.size = size
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.black.opacity(0.85))
                .frame(width: size, height: size)
                .background(.white.opacity(0.9), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}
