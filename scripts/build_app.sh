#!/bin/zsh
# 編譯並打包成 dist/鵝嘴.app
# 用法：scripts/build_app.sh [--open]
set -euo pipefail
cd "${0:A:h}/.."

build=(swift build -c release --scratch-path .build/app --product VideoDownloader)
"${build[@]}"
binary="$("${build[@]}" --show-bin-path)/VideoDownloader"

app="dist/鵝嘴.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/"
# SwiftPM 會把 SDK 版本標成最低支援版本，macOS 26 就會用舊外觀執行，這裡改回實際的 SDK
xcrun vtool -set-build-version macos 15.0 "$(xcrun --show-sdk-version)" -replace \
    -output "$app/Contents/MacOS/VideoDownloader" "$app/Contents/MacOS/VideoDownloader"
cp Resources/Info.plist "$app/Contents/"
# 圖示的原始檔是 AppIcon.icon，編譯後會有各種大小和深淺色版本
xcrun actool Resources/AppIcon.icon --compile "$app/Contents/Resources" --app-icon AppIcon --platform macosx \
    --minimum-deployment-target 15.0 --target-device mac --output-partial-info-plist .build/icon.plist >/dev/null
# SIGN_ID 可以換成自己的開發者憑證，預設是只能在本機用的簽章
codesign --force --sign "${SIGN_ID:--}" "$app"

echo "完成：$PWD/$app"
if [[ "${1:-}" == "--open" ]]; then open "$app"; fi
