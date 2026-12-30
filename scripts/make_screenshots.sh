#!/bin/zsh
# 用假資料產生 README 的截圖，存到 docs/。app 在背景執行，不會搶走焦點
set -euo pipefail
cd "${0:A:h}/.."

data="$(mktemp -d)"
trap 'rm -rf "$data"' EXIT
build=(swift build --scratch-path .build/app --product VideoDownloader)
"${build[@]}"

mkdir -p "$data/Thumbnails" docs
cat > "$data/convert.swift" <<'P'
import AppKit
let folder = URL(filePath: CommandLine.arguments[1])
for file in try FileManager.default.contentsOfDirectory(at: URL(filePath: "scripts/sample_thumbnails"), includingPropertiesForKeys: nil) where file.pathExtension == "svg" {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 960, pixelsHigh: 540, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSImage(contentsOf: file)!.draw(in: NSRect(x: 0, y: 0, width: 960, height: 540))
    let name = file.deletingPathExtension().lastPathComponent
    try bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.9])!.write(to: folder.appending(path: "Thumbnails/\(name).jpg"))
}
P
swift "$data/convert.swift" "$data"

app="$data/Demo.app"
mkdir -p "$app/Contents/MacOS"
cp Resources/Info.plist "$app/Contents/"
plutil -replace CFBundleIdentifier -string com.hiyori.videodownloader.demo "$app/Contents/Info.plist"
plutil -replace LSUIElement -bool true "$app/Contents/Info.plist"
xcrun vtool -set-build-version macos 15.0 "$(xcrun --show-sdk-version)" -replace \
    -output "$app/Contents/MacOS/VideoDownloader" "$("${build[@]}" --show-bin-path)/VideoDownloader" 2>/dev/null
codesign --force --sign - "$app" 2>/dev/null
open -g -W -n "$app" --args -dataFolder "$data" -demo YES
cp "$data"/screenshot-{dark,light}.png docs/
echo "完成：docs/screenshot-dark.png、docs/screenshot-light.png"
