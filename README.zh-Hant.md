# Mac Manager

<details>
<summary>繁體中文 · Languages (21)</summary>

[简体中文](README.md) · [English](README.en.md) · **繁體中文** · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [Русский](README.ru.md) · [Türkçe](README.tr.md) · [فارسی](README.fa.md) · [العربية](README.ar.md) · [हिन्दी](README.hi.md) · [Bahasa Indonesia](README.id.md) · [Nederlands](README.nl.md) · [Polski](README.pl.md) · [Svenska](README.sv.md) · [ไทย](README.th.md) · [Tiếng Việt](README.vi.md)

</details>

[3.0.0](https://github.com/wenkesong-li/MacManager/releases/tag/v3.0.0) · [DMG · Apple Silicon](https://github.com/wenkesong-li/MacManager/releases/download/v3.0.0/MacManager-3.0.0.dmg) · macOS 14+ · Swift 6 · [版本下載](https://github.com/wenkesong-li/MacManager/releases) · [簡體中文圖解指南](docs/USER_GUIDE.zh-CN.md)

作者 [文可颂](https://github.com/wenkesong-li) · [作者的儲存庫](https://github.com/wenkesong-li?tab=repositories) · [軟體儲存庫](https://github.com/wenkesong-li/MacManager)

從選單列就能查看剩餘空間、啟動本機服務。開啟主視窗後，可比較已安裝的工具版本、按專案整理建置檔案，或替螢幕截圖加上標註。

![總覽中的可用空間、CPU 和記憶體用量](assets/locales/zh-Hant.jpg)

## 首次使用

> 此套件採本機簽署，未經 Apple 公證。

1. 本指南對應 3.0.0 原始碼。請先核對版本、處理器架構和簽署說明，再將 **Mac Manager.app** 拖到「應用程式」。
2. 按一下選單列的 [**M**](assets/menu_bar.png) 查看系統狀態與常用捷徑。按兩下可開啟主視窗，按右鍵則會顯示工具選單。
3. 在「工具目錄」拖移或隱藏項目。「設定」提供三種主題和自訂快速鍵，請依實際需求授予權限。

**線上更新**　從 DMG 安裝 1.38.28 的使用者，可在「設定 → 關於與更新」點選「檢查更新」。App 會優先下載相符的已簽署差異更新檔，必要時改用完整安裝檔。

## 自訂工作區

- 在 M 面板點調色盤，選擇主題與淺色、深色或系統外觀。預設依 Mac 的偏好語言順序比對，可在設定中指定 21 種介面語言之一。部分說明仍以英文或原文顯示。
- 點磁碟查看空間分布，點 CPU 或記憶體依用量排列程序。首頁暱稱也會顯示在 M 面板。
- 最近 14 天開啟至少 3 次的工具，最多推薦 3 項。按右鍵可移除並停止推薦。關閉自動推薦會清除本機計數，保留固定項目。

<img src="assets/tray-theme.png" width="340" alt="自訂工作區">

## 常用功能在哪裡

| 區域 | 可執行的操作 |
| --- | --- |
| **清理與維護** | 檢視快取、記錄檔、垃圾桶和惡意軟體檢查結果。在「效能與維護」查看程序和登入項目。 |
| **應用程式與隱私權** | 移除前先核對應用程式和擴充功能，也可檢查更新及授權。 |
| **檔案空間** | 找出重複檔案與大型檔案，並排瀏覽資料夾、解壓縮，或新增 Finder 右鍵操作。 |
| **日常工具** | [框選範圍](assets/capture.png)後即可標註、辨識文字、翻譯或錄影。也可[裁切、旋轉圖片](assets/viewer.png)與搜尋剪貼簿記錄。 |
| **保持喚醒** | [設定計時器](assets/awake.png)。闔蓋時要讓 Mac 繼續執行工作，須接上電源並核准背景輔助程式。 |

## 管理本機開發環境

開啟「**開發空間 → 環境與部署 → 快速掃描**」。若找不到工具，請加入安裝目錄。啟動前先確認版本與執行檔路徑。

![掃描到的本機服務、版本與執行狀態](assets/environment.png)

- [啟動或重新啟動](assets/service-start.png)相容的 MySQL、Redis、Nginx、MinIO 與 Nacos。若要在登入時自動啟動應用程式或獨立服務，請先讓 Mac Manager 在登入時啟動。
- 先停止受管理的服務再[修改連接埠](assets/service-ports.png)。密碼選項依服務而異，變更設定後請重新確認登入時啟動的選項。
- 從[所有版本](assets/versions.png)比對本機與官方的 JDK、Node.js 或 Python，安裝支援的版本。切換預設版本只對新開啟的終端機生效。
- 使用 Homebrew 安裝套件，或以本機 Docker 部署支援的 MySQL、PostgreSQL 和 Redis 容器。
- 批次更新 Skill 前請先核對來源。在 [AI 快取與建置](assets/ai-builds.png) 按專案和版本整理舊檔，移到垃圾桶前可先在 Finder 檢視。

> 結束 Mac Manager 時，由它直接啟動的獨立服務也會停止。Homebrew 服務依各自的設定執行。永久刪除前請先停止建置並備份重要檔案。

## 從原始碼建置

在 Apple 晶片的 Mac 上準備 Git、Swift 6 和 Python 3。移除 `--app-only` 即可製作 DMG。簽署更新需[另行設定](docs/IN_APP_UPDATES.md)。

```bash
git clone https://github.com/wenkesong-li/MacManager.git
cd MacManager
BUILD_ARCHS="--arch arm64" bash scripts/build-dmg.sh --app-only
open ".build/dmg/Mac Manager.app"
```

<details>
<summary>自行驗證無遙測</summary>

查詢版本和安裝套件時可能會連線至供應商。下列指令僅檢查已安裝的應用程式套件。

檢查更新或搜尋 Skill 時，應用程式可能會連線至發佈來源。啟動 MinIO 或 Nacos 後，應用程式會透過本機回送位址確認服務是否有回應。

您可自行決定是否下載 MalwareBazaar 病毒碼。若已簽署檔案的雜湊值符合病毒碼，macOS 可能會透過 OCSP 向 Apple 查詢簽署憑證是否已被撤銷。

開啟 Mac Manager 後執行以下指令，查看應用程式套件內各程序目前的網路連線。已關閉的連線不會列出。

```bash
(
  app=$(cd "/Applications/Mac Manager.app" && pwd -P) || exit 1
  pids=$(ps -ww -axo pid=,comm= | awk -v prefix="$app/" '
    { pid=$1; sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "")
      if (index($0, prefix) == 1) print pid }' | paste -sd, -)
  if [ -n "$pids" ]; then
    ps -p "$pids" -o pid=,comm=
    lsof -nP -a -p "$pids" -i
  else
    echo "找不到執行中的 Mac Manager 程序。"
  fi
)
```

在原始碼根目錄執行以下指令，可檢查應用程式與更新元件（`Sparkle.framework`, `Autoupdate`, `Updater.app`, `Downloader.xpc`, `Installer.xpc`）使用的網路 API 和內嵌網址。

```bash
bash scripts/check-network-surface.sh "/Applications/Mac Manager.app"
```

</details>

## 使用條款

Mac Manager 3.0 新增的原創內容僅限非商業用途。第三方與既有程式碼保留各自的原授權。 [LICENSE](LICENSE) · [隱私權與安全性](SECURITY.md)
