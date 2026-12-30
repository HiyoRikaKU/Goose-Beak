import Foundation

/// 電腦上的 yt-dlp、ffmpeg、ffprobe
public struct Toolset: Sendable, Equatable {
    public var ytdlp: URL
    public var ffmpeg: URL
    public var ffprobe: URL
    /// 從 Finder 開啟的 app 拿不到終端機的 PATH，要自己補上，yt-dlp 才找得到 deno
    public var searchPath: String

    public enum Tool: String, CaseIterable, Sendable {
        case ytdlp = "yt-dlp"
        case ffmpeg, ffprobe
    }

    public struct Missing: Error, Equatable, Sendable {
        public let tools: [Tool]
    }

    static func defaultFolders(home: String = NSHomeDirectory()) -> [String] {
        [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/.local/bin",
            "\(home)/bin",
            "/opt/homebrew/Caskroom/miniforge/base/bin",
            "/opt/homebrew/Caskroom/miniconda/base/bin",
            "\(home)/miniforge3/bin",
            "\(home)/miniconda3/bin",
            "\(home)/anaconda3/bin",
            "\(home)/.deno/bin",
            "/opt/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin",
        ]
    }

    public static func locate() async -> Result<Toolset, Missing> {
        let folders = defaultFolders()
        if case .success(let tools) = locate(in: folders) { return .success(await tools.usingNewestYTDLP(in: folders)) }
        // 裝在不常見的位置時，問一次使用者的 shell
        let shellFolders = await loginShellFolders()
        let all = folders + shellFolders.filter { !folders.contains($0) }
        guard case .success(let tools) = locate(in: all) else { return locate(in: all) }
        return .success(await tools.usingNewestYTDLP(in: all))
    }

    /// 同一台電腦可能用 Homebrew 和 pip 各裝了一份 yt-dlp。網站常改版，舊版容易下載失敗，所以挑最新的
    private func usingNewestYTDLP(in folders: [String]) async -> Toolset {
        let copies = Self.copies(of: .ytdlp, in: folders)
        guard copies.count > 1 else { return self }
        let versions = await withTaskGroup(of: (URL, String?).self) { group in
            for copy in copies {
                var candidate = self
                candidate.ytdlp = copy
                group.addTask { [candidate] in (copy, await candidate.version(of: .ytdlp)) }
            }
            return await group.reduce(into: [URL: String]()) { $0[$1.0] = $1.1 }
        }
        var result = self
        result.ytdlp = Self.newest(copies, versions: versions) ?? ytdlp
        return result
    }

    /// 版本號是日期，例如 2026.12.12。版本相同時用排在前面的
    static func newest(_ copies: [URL], versions: [URL: String]) -> URL? {
        var best: (url: URL, version: String)?
        for copy in copies {
            guard let version = versions[copy] else { continue }
            if best == nil || version.compare(best!.version, options: .numeric) == .orderedDescending { best = (copy, version) }
        }
        return best?.url
    }

    static func copies(of tool: Tool, in folders: [String]) -> [URL] {
        folders
            .map { URL(filePath: $0).appending(path: tool.rawValue) }
            .filter { FileManager.default.isExecutableFile(atPath: $0.path(percentEncoded: false)) }
    }

    static func locate(in folders: [String]) -> Result<Toolset, Missing> {
        let found = Dictionary(uniqueKeysWithValues: Tool.allCases.map { ($0, copies(of: $0, in: folders).first) })
        let missing = Tool.allCases.filter { found[$0]! == nil }
        guard missing.isEmpty, let ytdlp = found[.ytdlp]!, let ffmpeg = found[.ffmpeg]!, let ffprobe = found[.ffprobe]! else {
            return .failure(Missing(tools: missing))
        }
        return .success(Toolset(ytdlp: ytdlp, ffmpeg: ffmpeg, ffprobe: ffprobe, searchPath: folders.joined(separator: ":")))
    }

    private static func loginShellFolders() async -> [String] {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let lines = Collected()
        let work = Task {
            try await ChildProcess().run(URL(filePath: shell), ["-lic", "echo VDPATH=$PATH"], environment: ProcessInfo.processInfo.environment) { source, line in
                if source == .out { lines.append(line) }
            }
        }
        let limit = Task {
            try await Task.sleep(for: .seconds(6))
            work.cancel()
        }
        _ = try? await work.value
        limit.cancel()
        guard let line = lines.all.last(where: { $0.hasPrefix("VDPATH=") }) else { return [] }
        return line.dropFirst("VDPATH=".count).split(separator: ":").map(String.init)
    }

    var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = searchPath
        env["PYTHONUTF8"] = "1"
        env["PYTHONUNBUFFERED"] = "1"
        env["LC_ALL"] = "en_US.UTF-8"
        return env
    }

    public func version(of tool: Tool) async -> String? {
        let (url, args) = switch tool {
        case .ytdlp: (ytdlp, ["--ignore-config", "--version"])
        case .ffmpeg: (ffmpeg, ["-version"])
        case .ffprobe: (ffprobe, ["-version"])
        }
        let lines = Collected()
        _ = try? await ChildProcess().run(url, args, environment: environment) { source, line in
            if source == .out { lines.append(line) }
        }
        guard let first = lines.all.first else { return nil }
        if tool == .ytdlp { return first }
        // 「ffmpeg version 9.0.1 Copyright …」取第三個字
        let words = first.split(separator: " ")
        return words.count > 2 ? String(words[2]) : first
    }
}
