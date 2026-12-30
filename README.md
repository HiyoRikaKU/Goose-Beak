<div align="center">

<img src="docs/icon.png" width="128" alt="鵝嘴的圖示">

# 鵝嘴

在 Mac 上下載 YouTube 和 Instagram 影片

**繁體中文** ｜ [English](README.en.md)

![macOS 15 以上](https://img.shields.io/badge/macOS-15%2B-1553AE)
![Swift 6](https://img.shields.io/badge/Swift-6-F6A13A)
[![MIT 授權](https://img.shields.io/badge/License-MIT-1553AE)](LICENSE)

</div>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshot-dark.png">
  <img src="docs/screenshot-light.png" alt="鵝嘴的主視窗和選單列小視窗">
</picture>

## 功能

- **貼上連結就下載：** 支援 YouTube 影片、Shorts、播放清單，以及 Instagram 貼文和 Reels，一次可以貼多個連結
- **從選單列下載：** 複製連結後點選單列的鵝頭，連結會自動帶入
- **影片或音訊：** 可以存成 MP4、MP3 或 M4A，畫質從 480p 到 4K
- **QuickTime 可以播放：** 遇到其他編碼會用 ffmpeg 轉成 H.264，也可以在設定裡改成不轉檔
- **縮圖牆：** 用畫面找影片，按空白鍵預覽，也能把檔案拖到其他 app
- **隨時看得到進度：** 縮圖和選單列圖示都會顯示

## 安裝

適用 macOS 15 以上、Apple 晶片的 Mac

1. 用 [Homebrew](https://brew.sh/zh-tw/) 安裝需要的工具

   ```bash
   brew install yt-dlp ffmpeg deno
   ```

2. 到 [Releases](https://github.com/HiyoRikaKU/Goose-Beak/releases/latest) 下載 zip，解壓縮後把「鵝嘴」拖到「應用程式」

3. 第一次打開時，macOS 會說無法驗證這個 app，因為它沒有經過 Apple 公證，請到「系統設定 → 隱私權與安全性」，往下捲到「安全性」，按「強制打開」

### 自己編譯

需要 Xcode 26 以上，自己編譯的 app 不會被 macOS 擋下

```bash
git clone https://github.com/HiyoRikaKU/Goose-Beak.git
cd Goose-Beak
scripts/build_app.sh
cp -R dist/鵝嘴.app /Applications/
```

## 使用方式

### 主視窗

1. 把連結貼到底部的輸入列
2. 選格式和畫質
3. 按「下載」，檔案會存到「下載項目」，位置可以在設定裡更改

### 選單列

1. 複製連結
2. 點右上角的鵝頭，第一次使用時 macOS 會詢問能不能讀取剪貼簿
3. 按「下載」

### 快捷鍵

| 按鍵 | 動作 |
|---|---|
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>V</kbd> | 下載剪貼簿裡的連結 |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>O</kbd> | 打開儲存位置 |
| <kbd>⌘</kbd> <kbd>K</kbd> | 清除已結束的項目 |
| <kbd>⌘</kbd> <kbd>,</kbd> | 設定 |
| 方向鍵 | 選取影片 |
| 空白鍵 | 預覽 |
| <kbd>Return</kbd> | 打開 |
| <kbd>Delete</kbd> | 從清單移除，不會刪除檔案 |

## 常見問題

<details>
<summary>YouTube 影片下載失敗</summary>

YouTube 常常改版，先更新 yt-dlp 再試一次

```bash
brew upgrade yt-dlp
```

電腦裡有好幾份 yt-dlp 時，鵝嘴會用版本最新的那一份

更新後請重新打開鵝嘴

</details>

<details>
<summary>顯示「需要登入才能下載」</summary>

到設定的「使用瀏覽器的登入狀態」，選你平常登入 Instagram 或 YouTube 的瀏覽器，再重新下載

選 Safari 的話，要先到「系統設定 → 隱私權與安全性 → 完全取用磁碟」允許鵝嘴

</details>

<details>
<summary>4K 影片為什麼要等比較久</summary>

YouTube 的 4K 影片不是 H.264，下載後要再轉檔，在 M4 上轉 4K 60fps 的影片，時間大約和影片長度一樣

到設定把「影片編碼」改成「保留原始編碼」就不會轉檔，但 QuickTime 可能無法播放

</details>

<details>
<summary>會收集我的資料嗎</summary>

不會，下載紀錄和縮圖只存在你的 Mac 上，位置是 `~/Library/Application Support/VideoDownloader`

</details>

## 開發

用 Xcode 打開 `Package.swift`，或直接用指令：

```bash
swift test                                      # 單元測試
LIVE=1 swift test --filter LiveTests            # 實際連網下載
SAMPLE=影片路徑 swift test --filter ConvertTests  # 用自己的影片測轉檔
scripts/build_app.sh --open                     # 打包並打開
scripts/make_screenshots.sh                     # 重新產生 README 的截圖
```

| 位置 | 內容 |
|---|---|
| `Sources/DownloaderCore` | 連結解析、呼叫 yt-dlp、下載進度、錯誤判斷、ffmpeg 轉檔 |
| `Sources/VideoDownloader` | SwiftUI 介面，選單和錯誤訊息的文字在 `Labels.swift` |
| `Resources/AppIcon.icon` | app 圖示，可以用 Icon Composer 打開，由 `scripts/make_icon.py` 產生 |
| `scripts` | 打包、產生圖示和截圖 |

歡迎回報問題和送出 pull request

## 使用提醒

請只下載你有權下載的影片，並遵守各網站的使用條款

## 致謝

- [yt-dlp](https://github.com/yt-dlp/yt-dlp)：下載影片
- [FFmpeg](https://ffmpeg.org)：合併與轉檔
- [Deno](https://deno.com)：yt-dlp 讀取 YouTube 時使用

## 授權

程式碼採用 [MIT](LICENSE) 授權

鵝的圖示和角色不在授權範圍內，著作權歸 HiyoRikaKU 所有，包含 app 圖示、選單列圖示和產生它們的圖形資料，如果要發布自己修改的版本，請換成你自己的圖示
